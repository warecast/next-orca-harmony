import {
  normalizeClipboardUploadBase64,
  sliceClipboardUploadChunks,
  TERMINAL_CLIPBOARD_SINGLE_FRAME_FALLBACK_BASE64_CHARS
} from '../../../features/terminal/terminal-attachment-paste';
import { t } from '../../../i18n/harmony-i18n';
import { isMethodNotFoundError } from '../../../mobile/orca-mobile';
import { readResult, RpcRefusal, RpcResponse } from '../../../protocol/reply-readers';
import { DirectTransport } from '../../../transport/direct-transport';
import { Workspace } from '../../../application/agent-catalog-service';

function readClipboardPathResult(response: RpcResponse): string {
  if (!response.ok) {
    throw new RpcRefusal(
      response.error?.message || t('transport.reply.desktopRefused'),
      response.error?.code || 'refused'
    );
  }
  if (typeof response.result === 'string' && response.result.length > 0) {
    return response.result;
  }
  if (response.result && typeof response.result === 'object') {
    const record = response.result as Record<string, Object>;
    if (typeof record['path'] === 'string' && (record['path'] as string).length > 0) {
      return record['path'] as string;
    }
  }
  throw new RpcRefusal(t('transport.reply.invalidReply'), 'invalid_reply');
}

export function resolveWorkspaceConnectionId(workspace: Workspace | undefined): string | null {
  if (!workspace || !workspace.raw) {
    return null;
  }
  const direct = workspace.raw['connectionId'];
  if (typeof direct === 'string' && direct.trim().length > 0) {
    return direct.trim();
  }
  const repoRaw = workspace.raw['repo'];
  if (repoRaw && typeof repoRaw === 'object') {
    const nested = (repoRaw as Record<string, Object>)['connectionId'];
    if (typeof nested === 'string' && nested.trim().length > 0) {
      return nested.trim();
    }
  }
  return null;
}

export async function uploadTerminalClipboardAttachment(
  client: DirectTransport,
  base64: string,
  connectionId: string | null,
  fileName?: string
): Promise<string> {
  const contentBase64 = normalizeClipboardUploadBase64(base64);
  const startParams: Record<string, Object> = {
    'expectedBase64Length': contentBase64.length
  };
  if (connectionId && connectionId.length > 0) {
    startParams['connectionId'] = connectionId;
  }
  const cleanName = (fileName ?? '').trim();
  if (cleanName.length > 0) {
    startParams['fileName'] = cleanName;
  }

  const startResponse = await client.request('clipboard.startImageUpload', startParams);
  if (!startResponse.ok) {
    const isMissingMethod =
      isMethodNotFoundError(startResponse.error?.code) ||
      isMethodNotFoundError(startResponse.error?.message);
    if (isMissingMethod && contentBase64.length <= TERMINAL_CLIPBOARD_SINGLE_FRAME_FALLBACK_BASE64_CHARS) {
      const fallbackParams: Record<string, Object> = {
        'contentBase64': contentBase64
      };
      if (connectionId && connectionId.length > 0) {
        fallbackParams['connectionId'] = connectionId;
      }
      const fallbackResponse = await client.request('clipboard.saveImageAsTempFile', fallbackParams);
      return readClipboardPathResult(fallbackResponse);
    }
    throw new RpcRefusal(
      startResponse.error?.message || t('transport.reply.desktopRefused'),
      startResponse.error?.code || 'refused'
    );
  }

  const startResult = readResult(startResponse);
  const uploadId = typeof startResult['uploadId'] === 'string' ? (startResult['uploadId'] as string) : '';
  if (!uploadId) {
    throw new RpcRefusal(t('transport.reply.invalidReply'), 'invalid_reply');
  }

  try {
    const chunks = sliceClipboardUploadChunks(contentBase64);
    for (let i = 0; i < chunks.length; i++) {
      const appendParams: Record<string, Object> = {
        'uploadId': uploadId,
        'offset': chunks[i].offset,
        'contentBase64': chunks[i].contentBase64
      };
      readResult(await client.request('clipboard.appendImageUploadChunk', appendParams));
    }
    const commitParams: Record<string, Object> = { 'uploadId': uploadId };
    const commitResponse = await client.request('clipboard.commitImageUpload', commitParams);
    return readClipboardPathResult(commitResponse);
  } catch (err) {
    const abortParams: Record<string, Object> = { 'uploadId': uploadId };
    await client.request('clipboard.abortImageUpload', abortParams).catch(() => {});
    if (err instanceof Error) {
      throw err;
    }
    throw new Error(String(err));
  }
}
