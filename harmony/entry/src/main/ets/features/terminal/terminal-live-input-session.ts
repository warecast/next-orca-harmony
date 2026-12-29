export const TERMINAL_LIVE_ENDED_SESSION_ECHO_MS: number = 500

export type LiveMirrorStepResult = {
  readonly eraseCount: number
  readonly appendText: string
  readonly nextSentText: string
  readonly heldText: string
}

export type LiveMirrorOptions = {
  readonly commitHeld: boolean
  readonly composing?: boolean
}

export type LiveMirrorStepFn = (
  sentText: string,
  fieldText: string,
  options: LiveMirrorOptions
) => LiveMirrorStepResult

export type LiveMirrorPayloadFn = (step: LiveMirrorStepResult) => string

export type TerminalLiveInputUpdate = {
  readonly payload: string
  readonly ignoredAsLateEcho: boolean
  readonly needsSettleTimer: boolean
  readonly heldText: string
  readonly sentText: string
}

export type TerminalLiveSessionEndResult = {
  readonly flushPayload: string
  readonly hadText: boolean
}

export class TerminalLiveInputSession {
  private readonly computeStep: LiveMirrorStepFn
  private readonly buildPayload: LiveMirrorPayloadFn

  private sentText: string = ''
  private heldText: string = ''
  private fieldText: string = ''
  private endedText: string = ''
  private endedAtMs: number = 0

  constructor(computeStep: LiveMirrorStepFn, buildPayload: LiveMirrorPayloadFn) {
    this.computeStep = computeStep
    this.buildPayload = buildPayload
  }

  getFieldText(): string {
    return this.fieldText
  }

  getSentText(): string {
    return this.sentText
  }

  getHeldText(): string {
    return this.heldText
  }

  hasActiveText(): boolean {
    return this.fieldText.length > 0 || this.sentText.length > 0 || this.heldText.length > 0
  }

  handleTextChange(
    nextFieldText: string,
    composing: boolean | undefined,
    nowMs: number = Date.now()
  ): TerminalLiveInputUpdate {
    if (
      this.sentText.length === 0 &&
      this.heldText.length === 0 &&
      this.endedText.length > 0 &&
      nowMs - this.endedAtMs <= TERMINAL_LIVE_ENDED_SESSION_ECHO_MS &&
      nextFieldText === this.endedText
    ) {
      return {
        payload: '',
        ignoredAsLateEcho: true,
        needsSettleTimer: false,
        heldText: '',
        sentText: ''
      }
    }

    if (
      nextFieldText !== this.endedText ||
      nowMs - this.endedAtMs > TERMINAL_LIVE_ENDED_SESSION_ECHO_MS
    ) {
      this.endedText = ''
      this.endedAtMs = 0
    }

    this.fieldText = nextFieldText
    const step = this.computeStep(this.sentText, nextFieldText, {
      commitHeld: false,
      composing: composing
    })
    const payload = this.buildPayload(step)
    this.sentText = step.nextSentText
    this.heldText = step.heldText

    return {
      payload: payload,
      ignoredAsLateEcho: false,
      needsSettleTimer: step.heldText.length > 0 && composing !== true,
      heldText: this.heldText,
      sentText: this.sentText
    }
  }

  commitHeld(): TerminalLiveInputUpdate {
    if (this.heldText.length === 0 && this.fieldText === this.sentText) {
      return {
        payload: '',
        ignoredAsLateEcho: false,
        needsSettleTimer: false,
        heldText: '',
        sentText: this.sentText
      }
    }
    const step = this.computeStep(this.sentText, this.fieldText, {
      commitHeld: true,
      composing: false
    })
    const payload = this.buildPayload(step)
    this.sentText = step.nextSentText
    this.heldText = step.heldText
    return {
      payload: payload,
      ignoredAsLateEcho: false,
      needsSettleTimer: false,
      heldText: this.heldText,
      sentText: this.sentText
    }
  }

  endSession(flushHeld: boolean, nowMs: number = Date.now()): TerminalLiveSessionEndResult {
    const hadText = this.hasActiveText()
    let flushPayload = ''
    if (flushHeld && (this.heldText.length > 0 || this.fieldText !== this.sentText)) {
      const committed = this.commitHeld()
      flushPayload = committed.payload
    }
    if (this.fieldText.length > 0) {
      this.endedText = this.fieldText
      this.endedAtMs = nowMs
    }
    this.sentText = ''
    this.heldText = ''
    this.fieldText = ''
    return { flushPayload: flushPayload, hadText: hadText }
  }

  clearCommitted(): void {
    this.sentText = ''
    this.heldText = ''
    this.fieldText = ''
    this.endedText = ''
    this.endedAtMs = 0
  }

  resetSession(nowMs: number = Date.now()): void {
    this.endSession(false, nowMs)
  }
}
