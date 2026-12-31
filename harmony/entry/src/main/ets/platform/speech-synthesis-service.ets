import { textToSpeech } from '@kit.CoreSpeechKit';
import { SpeechSynthesisService } from './contracts';
import { detectSpeechSynthesisLanguage, prepareSpeechSynthesisText } from './speech-synthesis-text';

function isTextToSpeechSupported(): boolean {
  try {
    return canIUse('SystemCapability.AI.TextToSpeech');
  } catch {
    return false;
  }
}

export class HarmonySpeechSynthesisService implements SpeechSynthesisService {
  private engine: textToSpeech.TextToSpeechEngine | null = null;
  private engineLanguage: string = '';
  private activeItemId: string = '';
  private activeRequestId: string = '';
  private requestCounter: number = 0;
  private readonly listeners: Array<(activeItemId: string) => void> = [];

  isAvailable(): boolean {
    return isTextToSpeechSupported();
  }

  getActiveItemId(): string {
    return this.activeItemId;
  }

  subscribe(listener: (activeItemId: string) => void): () => void {
    this.listeners.push(listener);
    return () => {
      const idx = this.listeners.indexOf(listener);
      if (idx >= 0) {
        this.listeners.splice(idx, 1);
      }
    };
  }

  async speak(itemId: string, rawText: string): Promise<boolean> {
    if (!this.isAvailable()) {
      return false;
    }
    const cleanId = itemId.trim();
    if (cleanId.length > 0 && cleanId === this.activeItemId) {
      await this.stop();
      return false;
    }
    const spokenText = prepareSpeechSynthesisText(rawText);
    if (!spokenText) {
      return false;
    }
    await this.stop();
    const targetLanguage = detectSpeechSynthesisLanguage(spokenText);
    const engine = await this.ensureEngine(targetLanguage);
    if (!engine) {
      return false;
    }
    this.requestCounter += 1;
    const requestId = `podpilot${Date.now()}${this.requestCounter}`;
    this.activeItemId = cleanId;
    this.activeRequestId = requestId;
    this.emit();
    try {
      const speakParams: textToSpeech.SpeakParams = {
        requestId,
        extraParams: {
          queueMode: 0,
          speed: 1,
          volume: 2,
          pitch: 1,
          languageContext: this.engineLanguage || targetLanguage,
          audioType: 'pcm',
          soundChannel: 3,
          playType: 1
        }
      };
      engine.speak(spokenText, speakParams);
      return true;
    } catch {
      this.clearActive(requestId);
      return false;
    }
  }

  async stop(): Promise<void> {
    const prevRequestId = this.activeRequestId;
    if (this.engine) {
      try {
        this.engine.stop();
      } catch {
        // Ignore stop failure on idle engine
      }
    }
    this.clearActive(prevRequestId);
  }

  shutdown(): void {
    this.clearActive(this.activeRequestId);
    if (this.engine) {
      try {
        this.engine.shutdown();
      } catch {
        // Ignore shutdown errors
      }
      this.engine = null;
      this.engineLanguage = '';
    }
  }

  private async ensureEngine(language: 'zh-CN' | 'en-US'): Promise<textToSpeech.TextToSpeechEngine | null> {
    if (this.engine && this.engineLanguage === language) {
      return this.engine;
    }
    if (this.engine) {
      try {
        this.engine.shutdown();
      } catch {
        // Ignore release errors
      }
      this.engine = null;
      this.engineLanguage = '';
    }
    const primary = await this.tryCreateEngine(language, language === 'en-US' ? 8 : 13);
    if (primary) {
      return primary;
    }
    if (language === 'en-US') {
      return await this.tryCreateEngine('zh-CN', 13);
    }
    return null;
  }

  private async tryCreateEngine(
    language: 'zh-CN' | 'en-US',
    person: number
  ): Promise<textToSpeech.TextToSpeechEngine | null> {
    try {
      const params: textToSpeech.CreateEngineParams = {
        language,
        person,
        online: 1
      };
      const engine = await textToSpeech.createEngine(params);
      const listener: textToSpeech.SpeakListener = {
        onStart: (_requestId: string, _response: textToSpeech.StartResponse): void => {},
        onComplete: (requestId: string, response: textToSpeech.CompleteResponse): void => {
          if (response.type === 1) {
            this.clearActive(requestId);
          }
        },
        onStop: (requestId: string, _response: textToSpeech.StopResponse): void => {
          this.clearActive(requestId);
        },
        onError: (requestId: string, _errorCode: number, _errorMessage: string): void => {
          this.clearActive(requestId);
        }
      };
      engine.setListener(listener);
      this.engine = engine;
      this.engineLanguage = language;
      return engine;
    } catch {
      return null;
    }
  }

  private clearActive(requestId: string): void {
    if (requestId && this.activeRequestId && requestId !== this.activeRequestId) {
      return;
    }
    if (!this.activeItemId && !this.activeRequestId) {
      return;
    }
    this.activeItemId = '';
    this.activeRequestId = '';
    this.emit();
  }

  private emit(): void {
    for (let i = 0; i < this.listeners.length; i++) {
      try {
        this.listeners[i](this.activeItemId);
      } catch {
        // Isolate subscriber errors
      }
    }
  }
}
