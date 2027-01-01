// The last few projects opened on this device, one entry per project. Each
// edit replaces its entry, so reopening one continues from the latest draft.
// Recovery snapshots are separate: they keep several versions of few projects.
const entries = 'entries', contents = 'contents'
const limit = 8, budget = 48 * 1024 * 1024
let connection
function open() {
  if (!connection) connection = new Promise((resolve, reject) => {
    const request = indexedDB.open('hive.studio.recent', 1)
    request.onupgradeneeded = () => {
      request.result.createObjectStore(entries, { keyPath:'key' }).createIndex('time','time')
      request.result.createObjectStore(contents)
    }
    request.onerror = () => reject(request.error)
    request.onsuccess = () => {
      const db = request.result
      db.onversionchange = () => { db.close(); connection = null }
      resolve(db)
    }
  }).catch(error => { connection = null; throw error })
  return connection
}

async function transaction(mode, operation) {
  const db = await open()
  return new Promise((resolve,reject) => {
    const tx = db.transaction([entries,contents],mode)
    tx.onabort = () => reject(tx.error || Error('Recent projects are unavailable.'))
    const result = operation(tx.objectStore(entries),tx.objectStore(contents))
    tx.oncomplete = () => resolve(result?.result ?? result?.value)
  })
}

// Store a project under its key. Without a key, reuse the entry that has the
// same first artboard and name, so opening one file twice keeps one entry.
// Resolves to the key used.
export function remember({ key, board, name, json }, time = Date.now()) {
  return transaction('readwrite',(list,files) => {
    const used = {}
    const write = () => {
      list.put({ key:used.value, board, name, time, bytes:new Blob([json]).size })
      files.put(json,used.value)
      let count = 0, size = 0
      const ordered = list.index('time').openCursor(null,'prev')
      ordered.onsuccess = () => {
        const row = ordered.result
        if (!row) return
        size += row.value.bytes
        if (++count > limit || size > budget) {
          files.delete(row.primaryKey)
          row.delete()
        }
        row.continue()
      }
    }
    if (key) {
      used.value = key
      write()
    } else {
      const all = list.getAll()
      all.onsuccess = () => {
        used.value = all.result.find(row => row.board === board && row.name === name)?.key ??
          Array.from(crypto.getRandomValues(new Uint8Array(12)),byte => byte.toString(16).padStart(2,'0')).join('')
        write()
      }
    }
    return used
  })
}
// Newest first.
export const recentList = async () => (await transaction('readonly',list => list.index('time').getAll())).reverse()
export const readRecent = key => transaction('readonly',(_,files) => files.get(key))
export const clearRecent = () => transaction('readwrite',(list,files) => {
  list.clear()
  files.clear()
})
