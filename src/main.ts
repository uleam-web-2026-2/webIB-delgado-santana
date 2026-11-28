import './app.css'
import { mount } from 'svelte'
import App from './App.svelte'


const app = mount(App, {
  target: document.getElementById('app')!,
})
// Registramos el Service Worker solo en producción.
if ('serviceWorker' in navigator && import.meta.env.PROD) {
  navigator.serviceWorker.register('/sw.js');
}
export default app
