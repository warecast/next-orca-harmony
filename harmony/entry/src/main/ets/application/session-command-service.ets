import {
  PROGRAM_STATUS_RUNTIME_CAPABILITY,
  sendMobileTerminalQueryReply,
  TERMINAL_ORDERED_INPUT_CAPABILITY,
  TERMINAL_QUERY_REPLY_INPUT_RUNTIME_CAPABILITY,
  TerminalSubscriptionSet
} from '../mobile/orca-mobile';
import { DirectTransport } from '../transport/direct-transport';
import { toRpcClientPort } from '../transport/rpc-client-port-adapter';
import {
  SendOutcome,
  TerminalInputOptions,
  TerminalInputSender
} from './terminal-input-sender';

export { SendOutcome };

class SingleTerminalSubscriptionSet implements TerminalSubscriptionSet {
  private readonly activeHandle: string;
  private readonly open: boolean;

  constructor(activeHandle: string, open: boolean) {
    this.activeHandle = activeHandle;
    this.open = open;
  }

  has(handle: string): boolean {
    return this.open && handle === this.activeHandle;
  }
}

export class SessionCommandService {
  private readonly sender: TerminalInputSender = new TerminalInputSender();
  private readonly clientIds: Map<string, string> = new Map();
  private readonly hostCapabilities: Map<string, string[]> = new Map();
  private readonly hostIdByClientId: Map<string, string> = new Map();

  setHostCapabilities(hostId: string, capabilities: string[]): void {
    if (hostId) {
      this.hostCapabilities.set(hostId, capabilities.slice());
    }
  }

  hasHostCapability(hostId: string, capability: string): boolean {
    const caps = this.hostCapabilities.get(hostId);
    return caps ? caps.includes(capability) : false;
  }

  setClientId(hostId: string, clientId: string): void {
    if (hostId && clientId) {
      this.clientIds.set(hostId, clientId);
      this.hostIdByClientId.set(clientId, hostId);
    }
  }

  private isOrderedCapableForClient(clientId?: string): boolean {
    if (!clientId) {
      return false;
    }
    const mappedHostId = this.hostIdByClientId.get(clientId);
    if (mappedHostId) {
      return this.hasHostCapability(mappedHostId, TERMINAL_ORDERED_INPUT_CAPABILITY);
    }
    if (clientId.startsWith('harmony-host-')) {
      return this.hasHostCapability(clientId.slice('harmony-host-'.length), TERMINAL_ORDERED_INPUT_CAPABILITY);
    }
    return false;
  }

  getClientId(hostId: string): string {
    if (!hostId) {
      return '';
    }
    const stored = this.clientIds.get(hostId);
    if (stored && stored.length > 0) {
      return stored;
    }
    return `harmony-host-${hostId}`;
  }

  canAdmit(client: DirectTransport, textLength: number = 1): boolean {
    return this.sender.canAdmit(client, textLength);
  }

  sendCommand(
    client: DirectTransport,
    terminal: string,
    text: string,
    enter: boolean,
    clientId?: string,
    onAdmission?: (admitted: boolean) => void
  ): Promise<SendOutcome> {
    const opts: TerminalInputOptions = {
      clientId,
      enter,
      control: enter,
      orderedCapable: this.isOrderedCapableForClient(clientId),
      onAdmission
    };
    return this.sender.send(client, terminal, text, opts);
  }

  sendApproval(
    client: DirectTransport,
    terminal: string,
    sequence: string,
    clientId?: string
  ): Promise<SendOutcome> {
    const opts: TerminalInputOptions = {
      clientId,
      enter: false,
      control: true,
      orderedCapable: this.isOrderedCapableForClient(clientId)
    };
    return this.sender.send(client, terminal, sequence, opts);
  }

  sendTerminalInput(
    client: DirectTransport,
    terminal: string,
    bytes: string,
    clientId?: string,
    gestureDeadlineMs?: number
  ): Promise<SendOutcome> {
    const opts: TerminalInputOptions = {
      clientId,
      enter: false,
      control: gestureDeadlineMs === undefined,
      gestureDeadlineMs,
      orderedCapable: this.isOrderedCapableForClient(clientId)
    };
    return this.sender.send(client, terminal, bytes, opts);
  }

  sendQueryReply(
    client: DirectTransport,
    hostId: string,
    terminal: string,
    bytes: string,
    clientId?: string,
    isSubscribed: boolean = true
  ): Promise<boolean> {
    return sendMobileTerminalQueryReply({
      bytes,
      client: toRpcClientPort(client),
      clientId: clientId && clientId.length > 0 ? clientId : null,
      connected: client.isAuthenticated(),
      handle: terminal,
      hostSupportsQueryReplyInput: this.hasHostCapability(hostId, TERMINAL_QUERY_REPLY_INPUT_RUNTIME_CAPABILITY),
      hostSupportsProgramStatus: this.hasHostCapability(hostId, PROGRAM_STATUS_RUNTIME_CAPABILITY),
      subscribedTerminals: new SingleTerminalSubscriptionSet(terminal, isSubscribed)
    });
  }

  cancelTerminal(terminal: string): void {
    this.sender.cancelTerminal(terminal);
  }

  cancelAll(): void {
    this.sender.cancelAll();
  }
}
