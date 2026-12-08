import { automationListSchema } from '../../mobile/src/automations/automation-reply-schema'
import { translate } from '../../mobile/src/i18n/mobile-i18n'

export function automationRows(result: unknown) {
  return automationListSchema.parse(result).map(({ automation }) => {
    const status = automation.enabled
      ? translate('harmony.automations.enabled', 'Enabled')
      : translate('bots.automations.paused', 'Paused')
    return {
      title: automation.name,
      detail: `${status} · ${automation.agentId}`,
      workspace: '',
      pane: ''
    }
  })
}
