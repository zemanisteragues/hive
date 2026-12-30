// Store snapshots apart from the fast, single-draft startup path. A transaction
// commits the new snapshot and prunes older data together, including across tabs.
const entries = 'entries', contents = 'contents'
const limit = 12, budget = 32 * 1024 * 1024
let connection
function open() {
  if (!connection) connection = new Promise((resolve, reject) => {
    const request = indexedDB.open('hive.studio.recovery', 1)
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
    tx.onabort = () => reject(tx.error || Error('Recovery storage unavailable.'))
    const result = operation(tx.objectStore(entries),tx.objectStore(contents))
    tx.oncomplete = () => resolve(result?.result)
  })
}

export function checkpoint(documentId, name, json, time = Date.now()) {
  // Keep the most recent edit in each 30-second interval per open document.
  const key = documentId + '-' + Math.floor(time / 30000)
  return transaction('readwrite',(list,files) => {
    list.put({ key, name, time, bytes:new Blob([json]).size })
    files.put(json,key)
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
  })
}
export const historyList = () => transaction('readonly',list => list.index('time').getAll())
export const readCheckpoint = key => transaction('readonly',(_,files) => files.get(key))
export const forgetCheckpoint = key => transaction('readwrite',(list,files) => {
  list.delete(key)
  files.delete(key)
})
