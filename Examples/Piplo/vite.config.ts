import { defineConfig } from 'vite'
import { viteSingleFile } from 'vite-plugin-singlefile'

export default defineConfig(({ mode }) => mode === 'offline' ? {
  plugins: [viteSingleFile({ outputFileName: 'Piplo.html' })],
  // Shared with the other standalone Hive examples. Preserve their files.
  build: { outDir: '../../dist', emptyOutDir: false },
} : {})
