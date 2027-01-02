export const start: (configJson: string) => Promise<string>
export const stop: () => Promise<string>
export const logout: () => Promise<string>
export const status: () => Promise<string>
export const openTunnel: (targetHostPort: string) => Promise<string>
export const closeTunnel: (tunnelId: string) => Promise<string>
export const updateNetwork: (networkJson: string) => Promise<string>
export const setForeground: (foreground: boolean) => Promise<string>
export const setEventCallback: (callback: ((eventJson: string) => void) | null) => void
export const sshGenerateKeypair: () => Promise<string>
export const sshOpenBridge: (configJson: string) => Promise<string>
export const sshCloseBridge: (bridgeId: string) => Promise<string>
export const sshGitRead: (requestJson: string) => Promise<string>
export const herdrGenerateKeypair: () => Promise<string>
export const herdrOpenBridge: (configJson: string) => Promise<string>
export const herdrCloseBridge: (bridgeId: string) => Promise<string>
