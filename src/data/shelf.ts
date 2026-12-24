/** One value that every window shares. A swap reads and writes it in one transaction, so two windows take turns. */
export interface Shelf<V> {
  swap<T>(f: (was: V | undefined) => [now: V, out: T]): Promise<T>
}

export function browserShelf<V>(name: string): Shelf<V> {
  let opening: Promise<IDBDatabase> | undefined
  const open = () => (opening ??= new Promise<IDBDatabase>((done, fail) => {
    const r = indexedDB.open(name, 1)
    r.onupgradeneeded = () => r.result.createObjectStore('it')
    r.onsuccess = () => done(r.result)
    r.onerror = () => fail(r.error)
  }))
  return {
    async swap(f) {
      const tx = (await open()).transaction('it', 'readwrite')
      const store = tx.objectStore('it')
      return new Promise((done, fail) => {
        const got = store.get(0)
        let out: ReturnType<typeof f>[1], refused: unknown
        got.onsuccess = () => {
          try { const [now, result] = f(got.result); out = result; if (now !== got.result) store.put(now, 0) } catch (e) { refused = e; tx.abort() }
        }
        tx.oncomplete = () => done(out)
        tx.onabort = tx.onerror = () => fail(refused ?? tx.error)
      })
    },
  }
}

export function memoryShelf<V>(): Shelf<V> {
  let it: V | undefined
  return { async swap(f) { const [now, out] = f(structuredClone(it)); it = now; return structuredClone(out) } }
}
