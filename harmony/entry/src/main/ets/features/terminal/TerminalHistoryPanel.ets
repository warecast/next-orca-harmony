import { formatRelativeTime } from '../../i18n/harmony-date-format';
import { t } from '../../i18n/harmony-i18n';
import { resolveAgentIcon } from '../../mobile/agent-icons';
import { AgentBrandIcon } from '../shared/AgentBrandIcon';
import {
  adapterTranslate,
  buildMobileAgentHistorySections,
  ChatAgent,
  chatAgents,
  MobileAgentHistoryCard
} from '../../mobile/orca-mobile';
import { systemKits } from '../../platform/system-kits-facade';
import { getWindowMetrics } from '../../state/WindowMetricsState';
import { AppLoadingBanner } from '../../ui/AppFormRows';
import { AppIcons } from '../../ui/AppIcons';
import { AppFilterChip, AppSecondaryButton } from '../../ui/AppPrimitives';
import {
  AppIconSize,
  AppRadius,
  AppSpacing,
  AppTouch,
  AppTypography,
  appScrollBarState,
  appScrollBarWidth
} from '../../ui/AppTheme';
import { appAccent } from '../../ui/AppAccentTheme';

export type HistoryScope = 'workspace' | 'project' | 'all';
export type HistorySortOrder = 'newest' | 'oldest';

export interface HistoryTimeGroup {
  key: string;
  label: string;
  rows: Record<string, Object>[];
}

@ComponentV2
export struct TerminalHistoryPanel {
  @Param busy: boolean = false;
  @Param errorMessage: string = '';
  @Param rows: Record<string, Object>[] = [];
  @Param currentWorkspacePath: string = '';
  @Param currentProjectPath: string = '';
  @Param historyScopePaths: string[] = [];

  @Event onResumeHistory: (row: Record<string, Object>) => void = () => {};
  @Event onHistoryScopeChange: (scope: HistoryScope) => void = () => {};

  private readonly listScroller: Scroller = new Scroller();

  @Local private query: string = '';
  @Local private historyScope: HistoryScope = 'workspace';
  @Local private historyAgentFilter: string = 'all';
  @Local private historySort: HistorySortOrder = 'newest';

  private historyRowAgent(row: Record<string, Object>): string {
    return String(row['agent'] ?? row['agentType'] ?? row['provider'] ?? '').trim().toLowerCase();
  }

  private historyRowTimestamp(row: Record<string, Object>): number {
    const raw: Object | undefined =
      row['updatedAt'] ?? row['modifiedAt'] ?? row['lastActivityAt'] ?? row['createdAt'] ?? row['timestamp'];
    if (typeof raw === 'number' && Number.isFinite(raw)) {
      return raw > 1e12 ? raw : raw * 1000;
    }
    if (typeof raw === 'string' && raw.trim().length > 0) {
      const asNum = Number(raw);
      if (Number.isFinite(asNum) && asNum > 0) {
        return asNum > 1e12 ? asNum : asNum * 1000;
      }
      const parsed = Date.parse(raw);
      if (Number.isFinite(parsed)) {
        return parsed;
      }
    }
    return 0;
  }

  private historyRowTimeLabel(row: Record<string, Object>): string {
    const ts = this.historyRowTimestamp(row);
    if (ts <= 0) {
      return String(row['updatedAt'] ?? row['modifiedAt'] ?? '');
    }
    return formatRelativeTime(ts);
  }

  private availableHistoryAgents(): string[] {
    const seen: Set<string> = new Set();
    const list: string[] = [];
    for (const row of this.rows) {
      const agent = this.historyRowAgent(row);
      if (agent && !seen.has(agent)) {
        seen.add(agent);
        list.push(agent);
      }
    }
    return list;
  }

  private agentDisplayLabel(agentId: string): string {
    if (agentId === 'all') {
      return t('terminal.panels.allAgents');
    }
    const found = chatAgents.find((a: ChatAgent) => a.id === agentId);
    return found ? found.label : agentId;
  }

  private historyScopeLabel(scope: HistoryScope): string {
    if (scope === 'workspace') {
      return t('terminal.panels.scopeWorkspace');
    }
    if (scope === 'project') {
      return t('terminal.panels.scopeProject');
    }
    return t('terminal.panels.scopeAll');
  }

  private filteredHistoryRows(): Record<string, Object>[] {
    const q = this.query.trim().toLowerCase();
    const wsPath = this.currentWorkspacePath.trim().replace(/\/+$/, '');
    const projPath = this.currentProjectPath.trim().replace(/\/+$/, '');
    const normalizedScopePaths = this.historyScopePaths
      .map((p: string) => p.trim().replace(/\/+$/, ''))
      .filter((p: string) => p.length > 0);
    const filtered = this.rows.filter((item: Record<string, Object>) => {
      if (this.historyAgentFilter !== 'all' && this.historyRowAgent(item) !== this.historyAgentFilter) {
        return false;
      }
      const rowPath = String(item['cwd'] ?? item['workspacePath'] ?? item['path'] ?? '').trim().replace(/\/+$/, '');
      const rowRepo = String(item['repoPath'] ?? item['projectPath'] ?? rowPath).trim().replace(/\/+$/, '');
      if (this.historyScope === 'workspace' && wsPath && rowPath && rowPath !== wsPath) {
        return false;
      }
      if (this.historyScope === 'project') {
        if (normalizedScopePaths.length > 0 && rowPath) {
          const matchesScope = normalizedScopePaths.some(
            (sp: string) => rowPath === sp || rowPath.startsWith(`${sp}/`) || rowRepo === sp || rowRepo.startsWith(`${sp}/`)
          );
          if (!matchesScope) {
            return false;
          }
        } else if (projPath && rowRepo && rowRepo !== projPath && !rowRepo.startsWith(`${projPath}/`)) {
          return false;
        }
      }
      if (!q) {
        return true;
      }
      const title = String(item['title'] ?? item['summary'] ?? '').toLowerCase();
      const agent = this.historyRowAgent(item);
      const branch = String(item['branch'] ?? item['workspaceName'] ?? '').toLowerCase();
      return title.includes(q) || agent.includes(q) || branch.includes(q);
    });

    return filtered.slice().sort((a: Record<string, Object>, b: Record<string, Object>) => {
      const ta = this.historyRowTimestamp(a);
      const tb = this.historyRowTimestamp(b);
      return this.historySort === 'newest' ? tb - ta : ta - tb;
    });
  }

  private fallbackGroupedHistory(rows: Record<string, Object>[]): HistoryTimeGroup[] {
    const now = new Date();
    const startOfToday = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
    const startOfYesterday = startOfToday - 24 * 60 * 60 * 1000;
    const todayRows: Record<string, Object>[] = [];
    const yesterdayRows: Record<string, Object>[] = [];
    const earlierRows: Record<string, Object>[] = [];
    for (const row of rows) {
      const ts = this.historyRowTimestamp(row);
      if (ts >= startOfToday) {
        todayRows.push(row);
      } else if (ts >= startOfYesterday) {
        yesterdayRows.push(row);
      } else {
        earlierRows.push(row);
      }
    }
    const groups: HistoryTimeGroup[] = [];
    if (todayRows.length > 0) {
      groups.push({ key: 'today', label: t('terminal.panels.today'), rows: todayRows });
    }
    if (yesterdayRows.length > 0) {
      groups.push({ key: 'yesterday', label: t('terminal.panels.yesterday'), rows: yesterdayRows });
    }
    if (earlierRows.length > 0) {
      groups.push({ key: 'earlier', label: t('terminal.panels.earlier'), rows: earlierRows });
    }
    return groups;
  }

  private groupedHistory(): HistoryTimeGroup[] {
    const preFiltered = this.filteredHistoryRows();
    if (preFiltered.length === 0) {
      return [];
    }
    const wsPath = this.currentWorkspacePath.trim();
    const projPath = this.currentProjectPath.trim();
    const scopeFilterPaths: string[] = this.historyScope === 'all'
      ? []
      : (this.historyScope === 'workspace'
          ? (wsPath ? [wsPath] : [])
          : (this.historyScopePaths.length > 0
              ? this.historyScopePaths
              : (projPath ? [projPath] : [])));
    const selectedAgents: string[] = this.historyAgentFilter === 'all'
      ? this.availableHistoryAgents()
      : [this.historyAgentFilter];
    if (selectedAgents.length === 0) {
      return this.fallbackGroupedHistory(preFiltered);
    }
    try {
      const officialSections = buildMobileAgentHistorySections(
        preFiltered as Array<Record<string, object>>,
        {
          query: this.query,
          agents: selectedAgents,
          sort: this.historySort,
          scope: this.historyScope,
          scopeFilterPaths: scopeFilterPaths,
          activeWorktreePath: wsPath || null,
          now: Date.now()
        },
        (key: string, fallback: string) => adapterTranslate(key, fallback)
      );
      const byId: Map<string, Record<string, Object>> = new Map();
      for (const row of preFiltered) {
        const id = String(row['id'] ?? row['sessionId'] ?? '');
        if (id) {
          byId.set(id, row);
        }
      }
      const mapped: HistoryTimeGroup[] = [];
      for (const sec of officialSections) {
        const mappedRows: Record<string, Object>[] = [];
        for (const card of sec.data as MobileAgentHistoryCard[]) {
          const raw = byId.get(card.id);
          if (raw) {
            mappedRows.push(raw);
          }
        }
        if (mappedRows.length > 0) {
          mapped.push({
            key: sec.key,
            label: sec.label,
            rows: mappedRows
          });
        }
      }
      if (mapped.length > 0) {
        return mapped;
      }
    } catch {
      // Fall back to local date grouping if adapter throws on unexpected row shape
    }
    return this.fallbackGroupedHistory(preFiltered);
  }

  private historyGroupMeta(groupKey: string): HistoryTimeGroup | undefined {
    return this.groupedHistory().find((g: HistoryTimeGroup) => g.key === groupKey);
  }

  @Builder
  private historyGroupHeader(groupKey: string) {
    Row({ space: AppSpacing.XSM }) {
      Text(this.historyGroupMeta(groupKey)?.label ?? '')
        .fontSize($r('app.float.orca_meta_size'))
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.orca_muted'))
      Text(String(this.historyGroupMeta(groupKey)?.rows.length ?? 0))
        .fontSize($r('app.float.orca_meta_size'))
        .fontColor($r('app.color.orca_muted'))
    }
    .width('100%')
    .padding({ top: 10, bottom: AppSpacing.XS, left: AppSpacing.XXS, right: AppSpacing.XXS })
  }

  build() {
    Column({ space: AppSpacing.MD }) {
      Row({ space: AppSpacing.XSM }) {
        ForEach(['workspace', 'project', 'all'] as HistoryScope[], (scope: HistoryScope) => {
          Column() {
            AppFilterChip({
              label: this.historyScopeLabel(scope),
              selected: this.historyScope === scope,
              fullWidth: true,
              chipHeight: AppTouch.ICON_BUTTON,
              onTap: () => {
                if (this.historyScope !== scope) {
                  this.historyScope = scope;
                  this.onHistoryScopeChange(scope);
                }
              }
            })
          }
          .layoutWeight(1)
        }, (scope: HistoryScope) => scope)
      }
      .width('100%')

      Row({ space: AppSpacing.SM }) {
        Search({
          value: this.query,
          placeholder: t('terminal.panels.searchHistoryPlaceholder')
        })
          .height(AppTouch.ICON_BUTTON)
          .borderRadius(AppRadius.CONTROL)
          .backgroundColor($r('app.color.orca_composer_control'))
          .border({ width: 0.5, color: $r('app.color.orca_input_border') })
          .fontColor($r('app.color.orca_foreground'))
          .placeholderColor($r('app.color.orca_muted'))
          .cancelButton({ style: CancelButtonStyle.INPUT })
          .enableKeyboardOnFocus(false)
          .maxFontScale(AppTypography.MAX_CHROME_SCALE)
          .layoutWeight(1)
          .onChange((value: string) => {
            this.query = value;
          })

        Button({ type: ButtonType.Capsule }) {
          Row({ space: AppSpacing.XS }) {
            SymbolGlyph(this.historySort === 'newest' ? $r('sys.symbol.arrow_down') : $r('sys.symbol.arrow_up'))
              .fontSize(AppIconSize.SM)
              .fontColor([$r('app.color.orca_foreground')])
            Text(
              this.historySort === 'newest'
                ? t('terminal.panels.newest')
                : t('terminal.panels.oldest')
            )
              .fontSize($r('app.float.orca_rowsubtitle_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_foreground'))
              .maxFontScale(AppTypography.MAX_CHROME_SCALE)
          }
        }
        .constraintSize({ minWidth: 68, minHeight: AppTouch.ICON_BUTTON })
        .height(AppTouch.ICON_BUTTON)
        .padding({ left: AppSpacing.MD, right: AppSpacing.MD })
        .backgroundColor($r('app.color.orca_composer_control'))
        .border({ width: 0.5, color: $r('app.color.orca_border') })
        .accessibilityText(t('terminal.panels.toggleSort'))
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
        .hoverEffect(HoverEffect.Highlight)
        .onClick(() => {
          systemKits.haptics.impact('light');
          this.historySort = this.historySort === 'newest' ? 'oldest' : 'newest';
        })
      }
      .width('100%')

      if (this.availableHistoryAgents().length > 0) {
        Scroll() {
          Row({ space: AppSpacing.XSM }) {
            ForEach(['all'].concat(this.availableHistoryAgents()), (agentId: string) => {
              Button({ type: ButtonType.Capsule }) {
                Row({ space: 5 }) {
                  if (agentId !== 'all' && resolveAgentIcon(agentId) !== undefined) {
                    AgentBrandIcon({
                      agentId: agentId,
                      iconSize: AppIconSize.MD,
                      iconRadius: 0,
                      onPrimary: this.historyAgentFilter === agentId
                    })
                  }
                  Text(this.agentDisplayLabel(agentId))
                    .fontSize($r('app.float.orca_rowsubtitle_size'))
                    .fontWeight(this.historyAgentFilter === agentId ? FontWeight.Medium : FontWeight.Regular)
                    .fontColor(
                      this.historyAgentFilter === agentId
                        ? $r('app.color.orca_button_primary_fg')
                        : $r('app.color.orca_foreground')
                    )
                    .maxFontScale(AppTypography.MAX_CHROME_SCALE)
                }
              }
              .height(AppTouch.ICON_BUTTON)
              .padding({ left: 14, right: 14 })
              .backgroundColor(
                this.historyAgentFilter === agentId
                  ? appAccent.primaryBg
                  : $r('app.color.orca_composer_control')
              )
              .border({ width: 0.5, color: $r('app.color.orca_border') })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
              .hoverEffect(HoverEffect.Highlight)
              .onClick(() => {
                systemKits.haptics.impact('light');
                this.historyAgentFilter = agentId;
              })
            }, (agentId: string) => `agent-chip:${agentId}`)
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .fadingEdge(true)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .align(Alignment.TopStart)
        .width('100%')
      }

      if (this.busy) {
        AppLoadingBanner({
          message: t('terminal.panels.loadingHistory'),
          cardRadius: AppRadius.SURFACE
        })
      } else if (this.groupedHistory().length === 0 && !this.errorMessage) {
        Column({ space: AppSpacing.MD }) {
          SymbolGlyph(AppIcons.HISTORY)
            .fontSize(28)
            .fontColor([$r('app.color.orca_text_tertiary')])
          Text(t('terminal.panels.noMatchingSessions'))
            .fontSize($r('app.float.orca_footnote_size'))
            .fontColor($r('app.color.orca_muted'))
          if (this.query.trim() || this.historyAgentFilter !== 'all' || this.historyScope !== 'all') {
            AppSecondaryButton({
              label: t('terminal.panels.resetFilters'),
              fullWidth: false,
              buttonHeight: AppTouch.ICON_BUTTON,
              onTap: () => {
                this.query = '';
                this.historyAgentFilter = 'all';
                this.historyScope = 'all';
                this.onHistoryScopeChange('all');
              }
            })
          }
        }
        .width('100%')
        .padding({ top: AppSpacing.XL })
        .alignItems(HorizontalAlign.Center)
      } else {
        List({ space: AppSpacing.XSM, scroller: this.listScroller }) {
          ForEach(this.groupedHistory(), (group: HistoryTimeGroup) => {
            ListItemGroup({ header: this.historyGroupHeader(group.key) }) {
              ForEach(group.rows, (row: Record<string, Object>, idx: number) => {
                ListItem() {
                  Row({ space: 10 }) {
                    if (resolveAgentIcon(this.historyRowAgent(row)) !== undefined) {
                      AgentBrandIcon({ agentId: this.historyRowAgent(row), iconSize: AppIconSize.XL, iconRadius: AppRadius.MARK })
                    } else {
                      SymbolGlyph(AppIcons.HISTORY)
                        .fontSize(AppIconSize.LG)
                        .fontColor([$r('app.color.orca_muted')])
                    }

                    Text(String(row['title'] ?? row['agent'] ?? '') || this.agentDisplayLabel(this.historyRowAgent(row)))
                      .fontSize($r('app.float.orca_footnote_size'))
                      .fontWeight(FontWeight.Medium)
                      .fontColor($r('app.color.orca_foreground'))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)

                    if (this.historyRowTimeLabel(row)) {
                      Text(this.historyRowTimeLabel(row))
                        .fontSize($r('app.float.orca_meta_size'))
                        .fontColor($r('app.color.orca_muted'))
                        .maxLines(1)
                        .maxFontScale(AppTypography.MAX_CHROME_SCALE)
                    }
                  }
                  .width('100%')
                  .constraintSize({ minHeight: 52 })
                  .padding({ left: 14, right: 14, top: 10, bottom: 10 })
                  .alignItems(VerticalAlign.Center)
                  .backgroundColor($r('app.color.orca_sheet_group'))
                  .borderRadius(AppRadius.SURFACE)
                  .border({ width: 0.5, color: $r('app.color.orca_border') })
                  .stateStyles({
                    normal: { .backgroundColor($r('app.color.orca_sheet_group')) },
                    pressed: { .backgroundColor($r('app.color.orca_pressed')) }
                  })
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                  .hoverEffect(HoverEffect.Highlight)
                  .accessibilityGroup(true)
                }
                .enabled(!this.busy)
                .onClick(() => {
                  systemKits.haptics.impact('light');
                  this.onResumeHistory(row);
                })
              }, (row: Record<string, Object>, idx: number) => `${group.key}:${idx}:${String(row['id'] ?? row['sessionId'] ?? '')}`)
            }
          }, (group: HistoryTimeGroup) => `${group.key}:${group.label}:${group.rows.length}`)
        }
        .cachedCount(6)
        .scrollBar(appScrollBarState(getWindowMetrics().windowBreakpoint, getWindowMetrics().is2in1))
        .scrollBarWidth(appScrollBarWidth(getWindowMetrics().windowBreakpoint, getWindowMetrics().is2in1))
        .fadingEdge(false)
        .layoutWeight(1)
        .width('100%')
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      }
    }
    .layoutWeight(1)
    .width('100%')
  }
}
