export type QuestionDraftCardIdentity = {
  itemId: string
  revision: number
}

export type PrunedQuestionDraftState = {
  selections: Record<string, string[]>
  customInputs: Record<string, string>
  skippedKeys: string[]
  changed: boolean
}

export function questionCardInstanceKey(itemId: string, revision: number): string {
  return `${itemId}:${revision}`
}

export function questionFieldDraftKey(itemId: string, revision: number, fieldId: string): string {
  return `${itemId}:${revision}:${fieldId}`
}

export function pruneQuestionDraftState(
  activeCards: readonly QuestionDraftCardIdentity[],
  selections: Record<string, string[]>,
  customInputs: Record<string, string>,
  skippedKeys: readonly string[]
): PrunedQuestionDraftState {
  const activePrefixes: string[] = []
  for (let i = 0; i < activeCards.length; i++) {
    const card = activeCards[i]
    activePrefixes.push(`${questionCardInstanceKey(card.itemId, card.revision)}:`)
  }

  const isActiveKey = (key: string): boolean => {
    for (let i = 0; i < activePrefixes.length; i++) {
      if (key.startsWith(activePrefixes[i])) {
        return true
      }
    }
    return false
  }

  let changed = false
  const nextSelections: Record<string, string[]> = {}
  const selectionKeys = Object.keys(selections)
  for (let i = 0; i < selectionKeys.length; i++) {
    const key = selectionKeys[i]
    if (isActiveKey(key)) {
      nextSelections[key] = selections[key]
    } else {
      changed = true
    }
  }

  const nextCustomInputs: Record<string, string> = {}
  const inputKeys = Object.keys(customInputs)
  for (let i = 0; i < inputKeys.length; i++) {
    const key = inputKeys[i]
    if (isActiveKey(key)) {
      nextCustomInputs[key] = customInputs[key]
    } else {
      changed = true
    }
  }

  const nextSkippedKeys: string[] = []
  for (let i = 0; i < skippedKeys.length; i++) {
    const key = skippedKeys[i]
    if (isActiveKey(key)) {
      nextSkippedKeys.push(key)
    } else {
      changed = true
    }
  }

  return {
    selections: nextSelections,
    customInputs: nextCustomInputs,
    skippedKeys: nextSkippedKeys,
    changed
  }
}
