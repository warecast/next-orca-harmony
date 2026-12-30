export class SingleFlightGenerationGuard {
  private generation = 0

  next(): number {
    this.generation += 1
    return this.generation
  }

  current(): number {
    return this.generation
  }

  isCurrent(gen: number): boolean {
    return gen === this.generation
  }

  invalidate(): void {
    this.generation += 1
  }
}
