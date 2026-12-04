import './app.css'
import { mount } from 'svelte'
import PatafielShell from './PatafielShell.svelte'

const app = mount(PatafielShell, {
  target: document.getElementById('app')!,
})

// Conservamos el registro del Service Worker de la rama taller13.
// IMPORTANTE: revisar la estrategia de caché de datos privados antes del despliegue.
if ('serviceWorker' in navigator && import.meta.env.PROD) {
  navigator.serviceWorker.register('/sw.js')
}

export default app
