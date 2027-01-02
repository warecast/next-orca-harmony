import { DEMO_SHOWCASE_HOST_PREFIX } from '../../state/demo-mode-mask';
import { HerdrHostRecord } from './herdr-host-config';
import {
  HerdrMachineInfo,
  HerdrTemplateInfo,
  HerdrTerminalInfo
} from './herdr-protocol';

export const DEMO_HOST_HERDR_ID: string = `${DEMO_SHOWCASE_HOST_PREFIX}herdr-1`;

export interface DemoHerdrShowcaseDataset {
  hosts: HerdrHostRecord[];
  terminalsByHost: Map<string, Map<string, HerdrTerminalInfo>>;
  templatesByHost: Map<string, HerdrTemplateInfo[]>;
  machinesByHost: Map<string, HerdrMachineInfo[]>;
}

function isZhLanguage(language: string): boolean {
  return (language || '').trim().toLowerCase().startsWith('zh');
}

export function buildDemoHerdrShowcaseDataset(
  language: string,
  now: number = Date.now()
): DemoHerdrShowcaseDataset {
  const zh = isZhLanguage(language);
  const host: HerdrHostRecord = {
    id: DEMO_HOST_HERDR_ID,
    name: 'Herdr Dev Box',
    host: '100.64.12.31',
    port: 22,
    username: 'demo',
    dialVia: 'tailscale',
    authMethod: 'key',
    hostKeyFingerprint: 'SHA256:DemoHerdrHostKeyFingerprint',
    hostKeyType: 'ssh-ed25519',
    remoteCommand: 'hc',
    lastOpenedAt: now - 30 * 1000,
    lastCoreVersion: '0.9.4'
  };

  const apiAuth: HerdrTerminalInfo = {
    address: 'dev-box/api-auth',
    name: 'api-auth',
    title: zh ? '审查 OAuth2 令牌轮换与权限边界' : 'Review OAuth2 token rotation & scopes',
    cwd: '/home/demo/projects/api-gateway',
    foregroundCwd: '/home/demo/projects/api-gateway',
    state: 'running',
    template: 'gemini-cli',
    cols: 120,
    rows: 38,
    createdMs: now - 25 * 60 * 1000,
    finishedMs: 0,
    statusMs: now - 90 * 1000,
    status: {
      state: 'blocked',
      kind: 'permission',
      title: zh ? '等待执行集成测试' : 'Approve integration tests',
      msg: zh ? '请求运行集成测试: go test ./auth/...' : 'Run integration tests: go test ./auth/...',
      app: 'gemini-cli',
      progress: null
    },
    labels: { 'project': 'api-gateway' },
    machineName: 'dev-box',
    isFinished: false
  };

  const streamWorker: HerdrTerminalInfo = {
    address: 'dev-box/stream-worker',
    name: 'stream-worker',
    title: zh ? '优化 WebSocket 帧压缩与心跳保活' : 'Optimize WebSocket framing & keepalive',
    cwd: '/home/demo/projects/relay-engine',
    foregroundCwd: '/home/demo/projects/relay-engine',
    state: 'running',
    template: 'zcode',
    cols: 120,
    rows: 38,
    createdMs: now - 18 * 60 * 1000,
    finishedMs: 0,
    statusMs: now - 30 * 1000,
    status: {
      state: 'working',
      kind: '',
      title: zh ? '运行基准测试' : 'Running benchmarks',
      msg: zh ? '正在运行 cargo test --release 基准校验…' : 'Running cargo test --release benchmarks…',
      app: 'zcode',
      progress: 68
    },
    labels: { 'project': 'relay-engine' },
    machineName: 'dev-box',
    isFinished: false
  };

  const aiderRefactor: HerdrTerminalInfo = {
    address: 'dev-box/aider-refactor',
    name: 'aider-refactor',
    title: zh ? '重构配置解析器并补充边界单测 (Aider)' : 'Refactor config parser & edge tests (Aider)',
    cwd: '/home/demo/projects/api-gateway',
    foregroundCwd: '/home/demo/projects/api-gateway',
    state: 'running',
    template: 'aider',
    cols: 120,
    rows: 38,
    createdMs: now - 14 * 60 * 1000,
    finishedMs: 0,
    statusMs: now - 45 * 1000,
    status: {
      state: 'working',
      kind: '',
      title: zh ? '正在应用补丁' : 'Applying edits',
      msg: zh
        ? 'aider 正在拆分 parse_config 并更新 6 个测试用例…'
        : 'aider is splitting parse_config and updating 6 test cases…',
      app: 'aider',
      progress: 42
    },
    labels: { 'project': 'api-gateway' },
    machineName: 'dev-box',
    isFinished: false
  };

  const deployLogs: HerdrTerminalInfo = {
    address: 'gpu-01/deploy-logs',
    name: 'deploy-logs',
    title: zh ? '检查边缘节点滚动发布日志' : 'Inspect edge rolling deploy logs',
    cwd: '/home/demo/projects/relay-engine',
    foregroundCwd: '/home/demo/projects/relay-engine',
    state: 'running',
    template: 'shell',
    cols: 120,
    rows: 38,
    createdMs: now - 42 * 60 * 1000,
    finishedMs: 0,
    statusMs: now - 6 * 60 * 1000,
    status: {
      state: 'done',
      kind: '',
      title: zh ? '滚动发布检查完成' : 'Rolling deploy verified',
      msg: zh ? '3 个区域节点健康检查全部通过' : 'Health checks passed across 3 regions',
      app: 'shell',
      progress: 100
    },
    labels: { 'project': 'relay-engine' },
    machineName: 'gpu-01',
    isFinished: false
  };

  const termMap = new Map<string, HerdrTerminalInfo>();
  termMap.set(apiAuth.address, apiAuth);
  termMap.set(streamWorker.address, streamWorker);
  termMap.set(aiderRefactor.address, aiderRefactor);
  termMap.set(deployLogs.address, deployLogs);

  const terminalsByHost = new Map<string, Map<string, HerdrTerminalInfo>>();
  terminalsByHost.set(DEMO_HOST_HERDR_ID, termMap);

  const templatesByHost = new Map<string, HerdrTemplateInfo[]>();
  templatesByHost.set(DEMO_HOST_HERDR_ID, [
    { name: 'gemini-cli', description: 'Gemini CLI agent' },
    { name: 'zcode', description: 'ZCode agent' },
    { name: 'aider', description: 'Aider CLI pair programmer' },
    { name: 'shell', description: 'Interactive Linux shell' }
  ]);

  const machinesByHost = new Map<string, HerdrMachineInfo[]>();
  machinesByHost.set(DEMO_HOST_HERDR_ID, [
    { name: 'dev-box', host: '100.64.12.31', status: 'online' },
    { name: 'gpu-01', host: '100.64.12.44', status: 'online' }
  ]);

  return {
    hosts: [host],
    terminalsByHost,
    templatesByHost,
    machinesByHost
  };
}
