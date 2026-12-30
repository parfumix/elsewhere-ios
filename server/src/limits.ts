import { readFileSync, writeFileSync } from "node:fs";

/** So many places a minute from one address. */
export class PerMinute {
  readonly most: number;
  #seen = new Map<string, number[]>();

  constructor(most: number) {
    this.most = most;
  }

  take(who: string, now = Date.now()): boolean {
    if (this.#seen.size > 5000) {
      for (const [key, times] of this.#seen) if (now - times[times.length - 1] >= 60_000) this.#seen.delete(key);
    }
    const recent = (this.#seen.get(who) ?? []).filter((t) => now - t < 60_000);
    if (recent.length >= this.most) return false;
    this.#seen.set(who, [...recent, now]);
    return true;
  }
}

/** Places made today, over all phones. Kept in a file, so a restart doesn't start the count again. */
export class PerDay {
  readonly most: number;
  readonly file: string;

  constructor(most: number, file: string) {
    this.most = most;
    this.file = file;
  }

  take(now = new Date()): boolean {
    const day = now.toISOString().slice(0, 10);
    const last = this.#read();
    const made = last.day === day ? last.made : 0;
    if (made >= this.most) return false;
    writeFileSync(this.file, JSON.stringify({ day, made: made + 1 }));
    return true;
  }

  #read(): { day?: string; made: number } {
    try {
      return JSON.parse(readFileSync(this.file, "utf8"));
    } catch (error) {
      if ((error as NodeJS.ErrnoException).code === "ENOENT") return { made: 0 };
      throw error;
    }
  }
}
