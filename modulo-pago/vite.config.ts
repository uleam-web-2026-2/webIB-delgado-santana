import { defineConfig } from "vite";

// Dos entradas: la página para probarlo solo (index.html) y el módulo
// que carga la aplicación principal. El módulo sale siempre con el mismo
// nombre, modulo-pago.js, porque la aplicación lo pide por su dirección.
export default defineConfig({
  build: {
    rollupOptions: {
      input: {
        index: "index.html",
        "modulo-pago": "src/modulo-pago.ts",
      },
      output: { entryFileNames: "[name].js" },
      // Sin esto, el bundler podría dejar de exportar el módulo.
      preserveEntrySignatures: "strict",
    },
  },
});
