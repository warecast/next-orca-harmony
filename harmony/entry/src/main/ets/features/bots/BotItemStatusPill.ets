import { botItemGroupOf, isClosedBotItemStatus } from '../../application/bot-management-service';
import { t } from '../../i18n/harmony-i18n';
import { BotItemEntry } from '../../mobile/orca-mobile';
import { OrcaStatusPill } from '../../ui/OrcaPrimitives';
import { OrcaActivityPill } from '../../ui/OrcaStatusIndicator';

export const EMPTY_BOT_ITEM: BotItemEntry = {
  uid: '',
  number: 0,
  title: '',
  description: '',
  status: 'planned',
  updatedAt: 0,
  age: '',
  needsYou: false,
  chatId: '',
  othersLastEventId: ''
};

export function botItemStatusLabel(status: string): string {
  const s = (status || '').toLowerCase();
  if (s === 'needs_you') {
    return t('bots.harmony.status.needsYou');
  }
  if (s === 'working' || s === 'in_progress') {
    return t('bots.harmony.status.inProgress');
  }
  if (s === 'waiting') {
    return t('bots.harmony.status.waiting');
  }
  if (s === 'planned') {
    return t('bots.harmony.status.planned');
  }
  if (s === 'snoozed') {
    return t('bots.harmony.status.snoozed');
  }
  if (s === 'done') {
    return t('bots.harmony.status.done');
  }
  if (s === 'canceled' || s === 'cancelled' || s === 'dismissed' || s === 'closed') {
    return t('bots.harmony.status.canceled');
  }
  return status || t('bots.harmony.status.planned');
}

export function botItemDisplayStatusLabel(item: BotItemEntry): string {
  const group = botItemGroupOf(item);
  if (group === 'closed') {
    return item.status === 'done'
      ? t('bots.harmony.status.done')
      : t('bots.harmony.status.canceled');
  }
  if (group === 'snoozed') {
    return t('bots.harmony.status.snoozed');
  }
  if (group === 'needs_you') {
    return t('bots.harmony.status.needsYou');
  }
  if (group === 'working') {
    return t('bots.harmony.status.inProgress');
  }
  if (group === 'waiting') {
    return t('bots.harmony.status.waiting');
  }
  return t('bots.harmony.status.planned');
}

@ComponentV2
export struct BotItemStatusPill {
  @Param item: BotItemEntry = EMPTY_BOT_ITEM;

  build() {
    if (this.item.status === 'done') {
      OrcaStatusPill({
        label: t('bots.harmony.status.done'),
        tone: 'done',
        leadingSymbol: $r('sys.symbol.checkmark_circle')
      })
    } else if (isClosedBotItemStatus(this.item.status)) {
      OrcaStatusPill({
        label: botItemStatusLabel(this.item.status),
        tone: 'muted',
        leadingSymbol: $r('sys.symbol.nosign')
      })
    } else if (botItemGroupOf(this.item) === 'snoozed') {
      OrcaStatusPill({
        label: t('bots.harmony.status.snoozed'),
        tone: 'muted',
        leadingSymbol: $r('sys.symbol.moon')
      })
    } else if (botItemGroupOf(this.item) === 'needs_you') {
      OrcaActivityPill({
        state: 'needs_you',
        label: t('bots.harmony.status.needsYou'),
        compact: true
      })
    } else if (botItemGroupOf(this.item) === 'working') {
      OrcaStatusPill({
        label: t('bots.harmony.status.inProgress'),
        tone: 'working',
        leadingSymbol: $r('sys.symbol.circle_righthalf_inset_filled')
      })
    } else if (botItemGroupOf(this.item) === 'waiting') {
      OrcaStatusPill({
        label: t('bots.harmony.status.waiting'),
        tone: 'muted',
        leadingSymbol: $r('sys.symbol.minus_circle_fill')
      })
    } else {
      OrcaStatusPill({
        label: botItemStatusLabel(this.item.status || 'planned'),
        tone: 'muted',
        leadingSymbol: $r('sys.symbol.circle_dashed')
      })
    }
  }
}
