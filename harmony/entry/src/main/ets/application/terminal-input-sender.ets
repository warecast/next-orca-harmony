import {
  MobileTerminalInputSender,
  TERMINAL_ORDERED_INPUT_MAX_BYTES,
  TERMINAL_ORDERED_INPUT_MAX_WAITERS,
  terminalOrderedInputByteLength
} from '../mobile/orca-mobile';
import { readTerminalAccepted, RpcResponse } from '../protocol/reply-readers';
import { DirectTransport } from '../transport/direct-transport';
import { toRpcClientPort } from '../transport/rpc-client-port-adapter';

export type SendOutcome = 'accepted' | 'rejected' | 'unknown' | 'disconnected' | 'dropped';

export interface TerminalInputOptions {
  clientId?: string;
  enter?: boolean;
  control?: boolean;
  gestureDeadlineMs?: number;
  inputKind?: string;
  orderedCapable?: boolean;
  onAdmission?: (admitted: boolean) => void;
}

interface InputClientIdentity {
  id: string;
  type: string;
}

interface InputRequestParams {
  terminal: string;
  text?: string;
  enter?: boolean;
  interrupt?: boolean;
  client?: InputClientIdentity;
  inputKind?: string;
}

interface InputEnqueueOptions {
  onAdmission?: (accepted: boolean) => void;
  control?: boolean;
  gestureDeadline?: number;
  isCurrent?: () => boolean;
}

export class TerminalInputSender {
  private readonly official: MobileTerminalInputSender = new MobileTerminalInputSender();
  private readonly terminalGenerations: Map<string, number> = new Map();
  private trackedBytes: number = 0;
  private trackedWaiters: number = 0;

  canAdmit(client: DirectTransport, textLength: number = 1): boolean {
    if (!client.isAuthenticated()) {
      return false;
    }
    const probeText = textLength > 0 ? ' '.repeat(Math.min(textLength, 4096)) : '';
    const extraScale = textLength > 4096 ? textLength - 4096 : 0;
    const estBytes = terminalOrderedInputByteLength({ text: probeText }) + extraScale * 3;
    return (
      this.trackedWaiters < TERMINAL_ORDERED_INPUT_MAX_WAITERS &&
      this.trackedBytes + estBytes <= TERMINAL_ORDERED_INPUT_MAX_BYTES
    );
  }

  async send(
    client: DirectTransport,
    terminal: string,
    text: string,
    options?: TerminalInputOptions
  ): Promise<SendOutcome> {
    if (!client.isAuthenticated()) {
      options?.onAdmission?.(false);
      return 'disconnected';
    }

    const enter = options?.enter === true;
    const clientId = options?.clientId ?? '';
    const inputKind = options?.inputKind ?? '';
    const deadline = options?.gestureDeadlineMs !== undefined
      ? Date.now() + options.gestureDeadlineMs
      : undefined;
    const clientIdentity: InputClientIdentity | undefined = clientId.length > 0
      ? { id: clientId, type: 'mobile' }
      : undefined;
    const params: InputRequestParams = {
      terminal,
      text,
      enter,
      client: clientIdentity,
      inputKind: inputKind.length > 0 ? inputKind : undefined
    };

    const byteCost = terminalOrderedInputByteLength(params);
    if (
      this.trackedWaiters >= TERMINAL_ORDERED_INPUT_MAX_WAITERS ||
      !Number.isFinite(byteCost) ||
      this.trackedBytes + byteCost > TERMINAL_ORDERED_INPUT_MAX_BYTES
    ) {
      options?.onAdmission?.(false);
      return 'rejected';
    }

    const gen = this.terminalGenerations.get(terminal) ?? 0;
    this.trackedBytes += byteCost;
    this.trackedWaiters += 1;

    let admitted = true;
    const enqueue: InputEnqueueOptions = {
      onAdmission: (accepted: boolean) => {
        admitted = accepted;
        options?.onAdmission?.(accepted);
      },
      control: options?.control === true || enter || inputKind.length > 0,
      gestureDeadline: deadline,
      isCurrent: () => (this.terminalGenerations.get(terminal) ?? 0) === gen
    };

    try {
      const rawReply = await this.official.request(
        toRpcClientPort(client),
        params,
        undefined,
        options?.orderedCapable === true,
        enqueue
      );
      if (!admitted) {
        return 'rejected';
      }
      if (!client.isAuthenticated()) {
        return 'disconnected';
      }
      if (deadline !== undefined && Date.now() > deadline && rawReply.ok) {
        const accepted = readTerminalAccepted(rawReply as RpcResponse);
        return accepted ? 'accepted' : 'dropped';
      }
      if (!rawReply.ok) {
        const code = rawReply.error?.code ?? '';
        if (code === 'disconnected' || code === 'closed') {
          return 'disconnected';
        }
        return 'rejected';
      }
      return readTerminalAccepted(rawReply as RpcResponse) ? 'accepted' : 'rejected';
    } catch {
      return client.isAuthenticated() ? 'unknown' : 'disconnected';
    } finally {
      this.trackedBytes = Math.max(0, this.trackedBytes - byteCost);
      this.trackedWaiters = Math.max(0, this.trackedWaiters - 1);
    }
  }

  cancelTerminal(terminal: string): void {
    const nextGen = (this.terminalGenerations.get(terminal) ?? 0) + 1;
    this.terminalGenerations.set(terminal, nextGen);
  }

  cancelAll(): void {
    this.official.cancelAll();
    const keys: string[] = [];
    this.terminalGenerations.forEach((_v: number, k: string) => {
      keys.push(k);
    });
    for (let i = 0; i < keys.length; i++) {
      const k = keys[i];
      this.terminalGenerations.set(k, (this.terminalGenerations.get(k) ?? 0) + 1);
    }
  }
}
