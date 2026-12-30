// Node refuses the way compiled Dart calls getRandomValues; browsers do not.
const c = globalThis.crypto;
Object.defineProperty(globalThis, 'crypto', {
  value: { getRandomValues: (a) => c.getRandomValues(a) },
});
