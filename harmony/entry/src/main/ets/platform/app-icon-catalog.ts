export const APP_ICON_DEFAULT_ID = 'midnight'
export const APP_ICON_RESET_ALREADY_DEFAULT_CODE = 17700309

export type AppIconOption = {
  id: string
  alternateName: string
  mediaName: string
  labelKey: string
}

export type AlternateIconStateLike = {
  readonly iconName: string
  readonly enabled: boolean
}

export const APP_ICON_CATALOG: readonly AppIconOption[] = [
  {
    id: 'midnight',
    alternateName: '',
    mediaName: 'app_icon_midnight',
    labelKey: 'settings.harmony.appearance.appIcon.names.midnight'
  },
  {
    id: 'daylight',
    alternateName: 'daylight',
    mediaName: 'app_icon_daylight',
    labelKey: 'settings.harmony.appearance.appIcon.names.daylight'
  },
  {
    id: 'lagoon',
    alternateName: 'lagoon',
    mediaName: 'app_icon_lagoon',
    labelKey: 'settings.harmony.appearance.appIcon.names.lagoon'
  },
  {
    id: 'aurora',
    alternateName: 'aurora',
    mediaName: 'app_icon_aurora',
    labelKey: 'settings.harmony.appearance.appIcon.names.aurora'
  },
  {
    id: 'sunrise',
    alternateName: 'sunrise',
    mediaName: 'app_icon_sunrise',
    labelKey: 'settings.harmony.appearance.appIcon.names.sunrise'
  },
  {
    id: 'graphite',
    alternateName: 'graphite',
    mediaName: 'app_icon_graphite',
    labelKey: 'settings.harmony.appearance.appIcon.names.graphite'
  }
]

export function findAppIconOption(iconId: string): AppIconOption | undefined {
  for (let i = 0; i < APP_ICON_CATALOG.length; i++) {
    if (APP_ICON_CATALOG[i].id === iconId) {
      return APP_ICON_CATALOG[i]
    }
  }
  return undefined
}

export function resolveActiveAppIconId(entries: readonly AlternateIconStateLike[]): string {
  for (let i = 0; i < entries.length; i++) {
    const entry = entries[i]
    if (!entry.enabled) {
      continue
    }
    for (let j = 0; j < APP_ICON_CATALOG.length; j++) {
      const opt = APP_ICON_CATALOG[j]
      if (opt.alternateName.length > 0 && opt.alternateName === entry.iconName) {
        return opt.id
      }
    }
  }
  return APP_ICON_DEFAULT_ID
}

export function isAlreadyDefaultIconError(code: number | undefined): boolean {
  return code === APP_ICON_RESET_ALREADY_DEFAULT_CODE
}
