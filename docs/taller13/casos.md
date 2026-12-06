
# Taller 13 · Casos sin red

Pruebas realizadas con `npm run build` y `npm run preview`, utilizando Google Chrome, el 28 de noviembre de 2026.

## Resultados de las pruebas

| Caso | Qué hicimos | Qué se vio | Por qué |
| --- | --- | --- | --- |
| 1. Una sola visita | Se borraron los datos del sitio, se recargó Patafiel con internet, se inició sesión y posteriormente se activó Offline y se recargó la página. | La aplicación abrió sin internet, pero mostró: "No se pudo validar la sesión. Revisa tu conexión". | El evento `install` almacenó los archivos necesarios para abrir la aplicación. Sin embargo, las consultas de la primera visita no quedaron todas disponibles mediante `fetch`, por lo que no se pudo validar la sesión sin conexión. |
| 2. Segunda visita | Se restableció la conexión, se recargó Patafiel, se consultó el detalle de la solicitud #10 y se regresó al listado. Después se activó Offline y se recargó la página. | Patafiel mostró las solicitudes registradas, incluyendo la solicitud #10 de Tommy, aunque algunas peticiones fallaron. | Durante la visita con internet, el evento `fetch` permitió guardar respuestas GET de Supabase. Al perder la conexión, `primeroRed()` recuperó las respuestas disponibles en caché. |
| 3. El detalle visitado | Se ingresó directamente a `#/solicitudes/10` sin internet y se recargó la página. | Se mostró automáticamente el detalle de la solicitud #10, incluyendo mascota, raza, fechas, monto, estado y la sección de comprobantes. | La petición GET del detalle se había realizado anteriormente con conexión. El Service Worker pudo responder utilizando una copia almacenada mediante `fetch`. |
| 4. Un detalle no visitado | Se intentó abrir directamente `#/solicitudes/8` sin internet y se recargó la página. | La aplicación continuó abierta, pero mostró: "Error al abrir el detalle: TypeError: Failed to fetch". | El evento `fetch` intentó recuperar la información de Supabase. Como no había conexión ni una copia disponible para esa petición GET, la consulta falló. |
| 5. Escribir sin red | Se mantuvo Offline y se intentó cancelar la solicitud #10, cuyo estado era "Pendiente de pago". | La solicitud conservó su estado en pantalla y apareció: "Error de conexión con Supabase. No se actualizó la solicitud en pantalla; verifica el estado antes de reintentar". | La cancelación utiliza una petición de escritura. El Service Worker no responde desde caché las peticiones que no son GET, por lo que la actualización necesita conexión con Supabase. |

## Evidencias

Las capturas de las pruebas se encuentran en la carpeta `docs/taller13/capturas/`.

- **Caso 1:** `capturas/caso1.png`
- **Caso 2:** `capturas/caso2.png`
- **Caso 3:** `capturas/caso3.png`
- **Caso 4:** `capturas/caso4.png`
- **Caso 5:** `capturas/caso5.png`
