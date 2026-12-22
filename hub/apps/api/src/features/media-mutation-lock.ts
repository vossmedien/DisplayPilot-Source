/**
 * Serializes the short filesystem/DB hand-off used by media promotion,
 * permanent deletion, and the orphan sweeper. Callers must never hold this
 * lock while reading a remote request body or doing other attacker-paced work.
 */
export class MediaMutationLock {
  private tail: Promise<void> = Promise.resolve();

  async run<T>(operation: () => Promise<T>): Promise<T> {
    const previous = this.tail;
    let release: () => void = () => {};
    const current = new Promise<void>((resolve) => { release = resolve; });
    const queued = previous.then(() => current);
    this.tail = queued;
    await previous;
    try {
      return await operation();
    } finally {
      release();
      if (this.tail === queued) this.tail = Promise.resolve();
    }
  }
}
