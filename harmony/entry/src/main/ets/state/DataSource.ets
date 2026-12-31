export class BasicDataSource<T> implements IDataSource {
  private listeners: DataChangeListener[] = [];
  private items: T[] = [];

  constructor(initial: T[] = []) {
    this.items = initial.slice();
  }

  totalCount(): number {
    return this.items.length;
  }

  getData(index: number): T {
    return this.items[index];
  }

  getAll(): T[] {
    return this.items.slice();
  }

  setItems(next: T[]): void {
    this.items = next.slice();
    this.notifyDataReload();
  }

  patchLastItem(item: T): void {
    const len = this.items.length;
    if (len === 0) {
      this.items.push(item);
      this.notifyDataAdd(0);
      return;
    }
    const lastIdx = len - 1;
    this.items[lastIdx] = item;
    this.notifyDataChange(lastIdx);
  }

  syncItems(
    next: T[],
    keyOf: (item: T, index: number) => string,
    equals?: (a: T, b: T) => boolean
  ): boolean {
    const prev = this.items;
    const prevLen = prev.length;
    const nextLen = next.length;

    if (prevLen === 0 || nextLen === 0) {
      this.setItems(next);
      return true;
    }

    if (nextLen >= prevLen) {
      let prefixMatches = true;
      for (let i = 0; i < prevLen; i++) {
        if (keyOf(prev[i], i) !== keyOf(next[i], i)) {
          prefixMatches = false;
          break;
        }
      }
      if (prefixMatches) {
        const changedIndices: number[] = [];
        for (let i = 0; i < prevLen; i++) {
          const same = equals ? equals(prev[i], next[i]) : prev[i] === next[i];
          if (!same) {
            changedIndices.push(i);
          }
        }
        this.items = next.slice();
        for (let i = 0; i < changedIndices.length; i++) {
          this.notifyDataChange(changedIndices[i]);
        }
        for (let i = prevLen; i < nextLen; i++) {
          this.notifyDataAdd(i);
        }
        return false;
      }
    }

    this.setItems(next);
    return true;
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener);
    }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const idx = this.listeners.indexOf(listener);
    if (idx >= 0) {
      this.listeners.splice(idx, 1);
    }
  }

  notifyDataReload(): void {
    for (const listener of this.listeners) {
      listener.onDataReloaded();
    }
  }

  notifyDataAdd(index: number): void {
    for (const listener of this.listeners) {
      listener.onDataAdd(index);
    }
  }

  notifyDataChange(index: number): void {
    for (const listener of this.listeners) {
      listener.onDataChange(index);
    }
  }

  notifyDataDelete(index: number): void {
    for (const listener of this.listeners) {
      listener.onDataDelete(index);
    }
  }
}
