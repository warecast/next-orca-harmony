import { formatTimeAgo } from '../../mobile/src/worktree/agent-lineage/agent-row-display'
import { translate } from '../../mobile/src/i18n/mobile-i18n'
import { botItemQuestionShape, type BotItemDecision } from '../../src/shared/bots/bot-item-ask'
import { botItemWaitingAsk } from '../../src/shared/bots/bot-item-question-answers'
import { BotItemShowReadSchema } from '../../src/shared/bots/bot-item-schema'
import { botItemsFromReply } from './bot-rows'

const asStr = (v: unknown): string => (typeof v === 'string' ? v : '')

function mapBotDecision(decision: BotItemDecision) {
  return {
    question: decision.question,
    multi: decision.multi === true,
    replies: decision.replies.map((reply) => ({
      label: reply.label,
      detail: reply.detail ?? '',
      recommended: reply.recommended === true
    }))
  }
}

export function botItemOpenAskFromShow(raw: unknown) {
  const parsed = BotItemShowReadSchema.safeParse(raw)
  if (!parsed.success) {
    return null
  }
  const { item, events } = parsed.data
  const waiting = botItemWaitingAsk(item, events)
  const fallback =
    !waiting &&
    item.status === 'needs_you' &&
    item.question?.decisions?.length &&
    !events.some((e) => e.id === item.question?.eventId)
      ? item.question
      : null
  if (!waiting && !fallback) {
    return null
  }
  const openIndices = waiting
    ? waiting.answers.flatMap((answer, idx) => (answer ? [] : [idx]))
    : fallback!.decisions!.map((_, idx) => idx)
  if (openIndices.length === 0) {
    return null
  }
  const decisions = waiting
    ? openIndices.map((idx) => mapBotDecision(waiting.shape.decisions[idx]!))
    : fallback!.decisions!.map(mapBotDecision)
  return {
    itemUid: item.uid,
    status: item.status,
    askId: waiting ? waiting.askId : fallback!.eventId,
    body: waiting ? waiting.shape.body : fallback!.text,
    openIndices,
    decisions
  }
}

function summarizeActivityEvent(ev: Record<string, unknown>): { summary: string; text: string } {
  const kind = asStr(ev.kind)
  const rawText = asStr(ev.text)
  const data = ev.data && typeof ev.data === 'object' ? (ev.data as Record<string, unknown>) : null
  if (kind === 'created') {
    return {
      summary: translate('harmony.bots.itemActivity.created', 'created this item'),
      text: rawText
    }
  }
  if (kind === 'status') {
    const toStatus = asStr(data?.status) || asStr(data?.to)
    return {
      summary: toStatus
        ? translate('harmony.bots.itemActivity.markedAs', 'marked as {{status}}', {
            status: toStatus
          })
        : translate('harmony.bots.itemActivity.updatedStatus', 'updated status'),
      text: rawText
    }
  }
  if (kind === 'snoozed') {
    return { summary: translate('bots.items.activity.snoozedBare', 'snoozed this'), text: rawText }
  }
  if (kind === 'unsnoozed') {
    return { summary: translate('bots.items.activity.unsnoozed', 'unsnoozed this'), text: rawText }
  }
  if (kind === 'reassigned') {
    const to = asStr(data?.to) || asStr(data?.owner)
    return {
      summary: to
        ? translate('harmony.bots.itemActivity.reassignedTo', 'reassigned to {{owner}}', {
            owner: to
          })
        : translate('harmony.bots.itemActivity.reassigned', 'reassigned'),
      text: rawText
    }
  }
  if (kind === 'question') {
    const shaped = botItemQuestionShape(ev)
    return {
      summary: translate('harmony.bots.itemActivity.askedQuestion', 'asked a question'),
      text: shaped?.body || rawText
    }
  }
  if (kind === 'comment') {
    return { summary: translate('harmony.bots.itemActivity.commented', 'commented'), text: rawText }
  }
  return {
    summary: kind || translate('harmony.bots.itemActivity.updated', 'updated'),
    text: rawText
  }
}

export function botItemDetailFromShow(raw: unknown) {
  const parsed = BotItemShowReadSchema.safeParse(raw)
  if (!parsed.success) {
    return null
  }
  const now = Date.now()
  const { item, events } = parsed.data
  const mappedItems = botItemsFromReply({ items: [item] })
  if (mappedItems.length === 0) {
    return null
  }
  const openAsk = botItemOpenAskFromShow(raw)
  const mappedEvents = events.map((ev) => {
    const rec = ev as unknown as Record<string, unknown>
    const actor =
      rec.actor && typeof rec.actor === 'object' ? (rec.actor as Record<string, unknown>) : null
    const actorName =
      asStr(actor?.name) ||
      asStr(actor?.kind) ||
      translate('harmony.bots.itemActivity.defaultActor', 'Bot')
    const at = typeof rec.at === 'number' ? rec.at : 0
    const { summary, text } = summarizeActivityEvent(rec)
    return {
      id: asStr(rec.id),
      kind: asStr(rec.kind),
      actorName,
      summary,
      text,
      at,
      age: at > 0 ? formatTimeAgo(at, now, translate) : ''
    }
  })
  return {
    item: mappedItems[0],
    openAsk,
    events: mappedEvents
  }
}
