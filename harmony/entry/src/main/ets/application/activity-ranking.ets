import { HomeRow } from '../mobile/orca-mobile';

export const ACTIVITY_PRIORITY_NEEDS_YOU = 0;
export const ACTIVITY_PRIORITY_UNREAD = 1;
export const ACTIVITY_PRIORITY_WORKING = 2;
export const ACTIVITY_PRIORITY_IDLE = 3;
export const ACTIVITY_PRIORITY_OFFLINE = 4;

const BARE_WORKING_LABELS: ReadonlySet<string> = new Set([
  'working',
  'running',
  '运行中',
  '工作中',
  '处理中',
  '执行中'
]);

function normalizedStatusWord(raw: string | undefined): string {
  return (raw ?? '').trim().toLowerCase();
}

function stripTrailingEllipsis(text: string): string {
  return text.trim().replace(/(?:\.{3}|…)+$/g, '').trim();
}

export function isNeedsYouActivityRow(row: HomeRow): boolean {
  if (row.offline || row.stale) {
    return false;
  }
  if ((row.needsYou ?? 0) > 0 || row.asking === true) {
    return true;
  }
  const st = normalizedStatusWord(row.state);
  const dot = normalizedStatusWord(row.dot);
  return st === 'waiting' ||
    st === 'blocked' ||
    st === 'permission' ||
    st === 'needs-you' ||
    st === 'needs_you' ||
    dot === 'waiting' ||
    dot === 'blocked' ||
    dot === 'permission';
}

export function isWorkingActivityRow(row: HomeRow, isBot: boolean): boolean {
  if (row.offline || row.stale || (isBot && row.paused)) {
    return false;
  }
  const st = normalizedStatusWord(row.state);
  const dot = normalizedStatusWord(row.dot);
  return st === 'working' ||
    st === 'monitoring' ||
    st === 'running' ||
    st === 'streaming' ||
    dot === 'working' ||
    dot === 'monitoring' ||
    dot === 'running';
}

/**
 * Ranks Activity/Feed rows in the same tier order as upstream Agent Activity (#58994):
 * needs-you (0) > unread (1) > working (2) > idle (3) > offline/stale (4).
 */
export function activityRowPriority(row: HomeRow, isBot: boolean): number {
  if (row.offline || row.stale) {
    return ACTIVITY_PRIORITY_OFFLINE;
  }
  if (isNeedsYouActivityRow(row)) {
    return ACTIVITY_PRIORITY_NEEDS_YOU;
  }
  if (row.unread === true) {
    return ACTIVITY_PRIORITY_UNREAD;
  }
  if (isWorkingActivityRow(row, isBot)) {
    return ACTIVITY_PRIORITY_WORKING;
  }
  return ACTIVITY_PRIORITY_IDLE;
}

export function compareActivityRows(a: HomeRow, b: HomeRow, isBot: boolean): number {
  const priorityDiff = activityRowPriority(a, isBot) - activityRowPriority(b, isBot);
  if (priorityDiff !== 0) {
    return priorityDiff;
  }
  const activityDiff = (b.activityAt ?? 0) - (a.activityAt ?? 0);
  if (activityDiff !== 0) {
    return activityDiff;
  }
  return a.title.localeCompare(b.title);
}

/** True when a status line only says bare "Working..." / "运行中..." without a concrete step or duration. */
export function isRedundantWorkingCopy(text: string): boolean {
  const stripped = stripTrailingEllipsis(text).toLowerCase();
  if (!stripped) {
    return false;
  }
  return BARE_WORKING_LABELS.has(stripped);
}

/**
 * Drops duplicate status copy under a status pill, section header, or "Working for ..." indicator
 * while preserving concrete steps, messages, and elapsed-time labels.
 */
export function sanitizeActivityDetail(
  detail: string | undefined,
  existingLabel: string | undefined,
  suppressBareWorking: boolean
): string {
  const trimmed = (detail ?? '').trim();
  if (!trimmed) {
    return '';
  }
  const normalizedDetail = stripTrailingEllipsis(trimmed).toLowerCase();
  const normalizedExisting = stripTrailingEllipsis(existingLabel ?? '').toLowerCase();
  if (normalizedExisting && normalizedDetail === normalizedExisting) {
    return '';
  }
  if (suppressBareWorking && isRedundantWorkingCopy(trimmed)) {
    return '';
  }
  return trimmed;
}
