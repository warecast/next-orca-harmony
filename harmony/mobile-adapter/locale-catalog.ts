import { SUPPORTED_UI_LOCALES, type SupportedUiLocale } from '../../src/shared/i18n/ui-locale'

export type LocaleCatalog = Readonly<Record<string, unknown>>
export type LocaleCatalogLoader = (
  locale: Exclude<SupportedUiLocale, 'en'>
) => LocaleCatalog | Promise<LocaleCatalog>
export type LocaleCatalogArrivalListener = (
  locale: Exclude<SupportedUiLocale, 'en'>,
  catalog: LocaleCatalog
) => void

const SUPPORTED_LOCALE_SET = new Set<string>(SUPPORTED_UI_LOCALES)
const registeredCatalogs = new Map<string, LocaleCatalog>()
const arrivalListeners = new Set<LocaleCatalogArrivalListener>()
let catalogLoader: LocaleCatalogLoader | null = null

function isLocaleCatalog(value: unknown): value is LocaleCatalog {
  return typeof value === 'object' && value !== null && !Array.isArray(value)
}

function readGlobalCatalogLoader(): LocaleCatalogLoader | null {
  const host = globalThis as { __orcaHarmonyLocaleCatalogLoader?: unknown }
  return typeof host.__orcaHarmonyLocaleCatalogLoader === 'function'
    ? (host.__orcaHarmonyLocaleCatalogLoader as LocaleCatalogLoader)
    : null
}

function readGlobalCatalogMap(): Record<string, unknown> | null {
  const host = globalThis as { __orcaHarmonyLocaleCatalogs?: unknown }
  return isLocaleCatalog(host.__orcaHarmonyLocaleCatalogs) ? host.__orcaHarmonyLocaleCatalogs : null
}

export function setLocaleCatalogLoader(loader: LocaleCatalogLoader | null): void {
  catalogLoader = loader
}

export function registerLocaleCatalog(locale: string, catalog: LocaleCatalog): void {
  if (!SUPPORTED_LOCALE_SET.has(locale)) {
    throw new Error(`Unsupported catalog: ${locale}`)
  }
  if (!isLocaleCatalog(catalog)) {
    throw new Error(`Invalid catalog payload for ${locale}`)
  }
  registeredCatalogs.set(locale, catalog)
  if (locale !== 'en') {
    const nonEnLocale = locale as Exclude<SupportedUiLocale, 'en'>
    for (const listener of arrivalListeners) {
      listener(nonEnLocale, catalog)
    }
  }
}

export function registerLocaleCatalogMap(entries: Readonly<Record<string, LocaleCatalog>>): void {
  for (const [locale, catalog] of Object.entries(entries)) {
    registerLocaleCatalog(locale, catalog)
  }
}

export function hasRegisteredLocaleCatalog(locale: string): boolean {
  return registeredCatalogs.has(locale)
}

export async function importLocaleCatalog(locale: string): Promise<LocaleCatalog> {
  if (!SUPPORTED_LOCALE_SET.has(locale)) {
    throw new Error(`Unsupported catalog: ${locale}`)
  }
  if (locale === 'en') {
    return registeredCatalogs.get('en') ?? {}
  }
  const cached = registeredCatalogs.get(locale)
  if (cached) {
    return cached
  }
  const globalEntry = readGlobalCatalogMap()?.[locale]
  if (isLocaleCatalog(globalEntry)) {
    registeredCatalogs.set(locale, globalEntry)
    return globalEntry
  }
  const loader = catalogLoader ?? readGlobalCatalogLoader()
  if (loader) {
    const loaded = await loader(locale as Exclude<SupportedUiLocale, 'en'>)
    if (!isLocaleCatalog(loaded)) {
      throw new Error(`Invalid locale catalog returned for ${locale}`)
    }
    registeredCatalogs.set(locale, loaded)
    return loaded
  }
  throw new Error(`Locale catalog loader not initialized for ${locale}`)
}

export function onLocaleCatalogArrival(listener: LocaleCatalogArrivalListener): () => void {
  arrivalListeners.add(listener)
  return () => {
    arrivalListeners.delete(listener)
  }
}
