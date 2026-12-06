## Decisión 1 
Elegimos la Mecánica 1 que es el contenedor con el scroll horizontal, porque la tabla es la herramienta de trabajo principal de este rol.
Para el administrador, la consecuencia es que puede ver todas las columnas del registro deslizando la tabla horizontalmente en su celular y vimos que funciona bien en 360px

## Decisión 2 

Elegimos mostrar únicamente las columnas Mascota, Solicitante, Fecha, Estado y Acción porque son los datos mínimos e indispensables para que el administrador priorice su trabajo diario, lo que hace que se vea bien en los dispositivos y lo que se pierde es información secundaria de la postulación como el teléfono, cédula o dirección del solicitante, la cual se relega a la pantalla detallada mediante la acción "Ver detalles".

## Semana 10 · Dónde vive cada cosa

| Dato | Clase | Dónde vive | Por qué ahí | Qué arriesga |
|---|---|---|---|---|
| Solicitudes de cuidado | Negocio | Supabase (PostgreSQL) | Es la fuente principal de los registros y permite consultar los cambios persistentes. | Problemas de conexión o permisos RLS pueden impedir operaciones. |
| Token de autenticación | Sesión | localStorage, administrado por Supabase Auth | Permite mantener la sesión después de recargar la página. | Puede quedar expuesto si existe una vulnerabilidad XSS. |
| Filtro de estados | Interfaz | localStorage | Conserva la preferencia seleccionada después de recargar. | El valor puede ser alterado, por eso se valida antes de utilizarlo. |
| Borrador de solicitud | Interfaz | sessionStorage | Recupera los campos del formulario al recargar la pestaña. | Los datos pueden perderse al cerrar la pestaña y el almacenamiento es accesible desde scripts de la página. |

### La copia vieja

**Problema identificado:** Cuando dos sesiones consultan la misma solicitud, una de ellas puede conservar un estado anterior mientras otra ya lo modificó en Supabase.

**Alternativa 1: recargar antes de cambiar el estado.**
Permite consultar información reciente, pero no garantiza que el registro no cambie entre la consulta y la actualización.

**Alternativa 2: PATCH condicional.**
La actualización se realiza únicamente si el estado almacenado en Supabase todavía coincide con el estado esperado por la pantalla.

**Decisión:** Se eligió el PATCH condicional porque la comprobación del estado forma parte de la operación de actualización y evita sobrescribir un cambio posterior. Se descartó utilizar solamente una recarga previa porque no elimina el problema de concurrencia.

**Resultado:** Si la solicitud ya cambió, el PATCH devuelve una lista vacía. La aplicación consulta el estado actual, actualiza el listado y muestra un aviso. Por ejemplo, en la prueba de la solicitud #4, el PATCH devolvió [] y la consulta posterior confirmó el estado cancelada.

**Permisos:** Si Supabase no autoriza la actualización, la aplicación no debe presentar el cambio como exitoso.


## Semana 13 · Instalar y abrir sin señal

### D1 · Qué se guarda al instalar

En Patafiel se utiliza una caché llamada `patafiel-v1`, que permite almacenar los archivos necesarios para abrir la aplicación sin conexión a internet.

**1. ¿Qué contiene BASE y por qué?**

La lista BASE contiene cuatro elementos:

- `/`: almacena la página principal de Patafiel.
- `/manifest.webmanifest`: contiene el nombre, los colores y la configuración de instalación.
- `/icono-192.png`: ícono de 192 × 192 píxeles utilizado por la aplicación.
- `/icono-512.png`: ícono de 512 × 512 píxeles utilizado para su instalación.

**2. ¿Por qué los archivos de /assets/ no están escritos en BASE?**

Los archivos JavaScript y CSS de Patafiel son generados automáticamente por Vite durante `npm run build`.

Sus nombres cambian en cada compilación. Por eso, el Service Worker lee el HTML durante `install`, identifica las rutas de `/assets/` y guarda esos archivos en la caché.

Esto permite que la interfaz se cargue incluso cuando no hay conexión.

**3. ¿Qué no guardamos al instalar y por qué?**

No se guardan inicialmente todas las solicitudes de cuidado, los comprobantes de pago ni las respuestas de Supabase.

Estos datos cambian constantemente y deben consultarse desde la fuente para obtener información actualizada.

Durante las visitas posteriores, el evento `fetch` puede guardar respuestas GET de Supabase, que podrán recuperarse sin conexión cuando exista una copia.

Las operaciones de escritura, como cancelar una solicitud, no se guardan en caché porque necesitan comunicarse con Supabase para confirmar los cambios.


### D2 · Primero la caché o primero la red

| Petición | Estrategia | Por qué |
| --- | --- | --- |
| `/assets/…` | Primero la caché (`primeroCache`) | Los archivos JavaScript y CSS de Patafiel se guardan durante `install`. Como Vite cambia sus nombres en cada compilación, podemos utilizar la copia guardada sin mantener una versión antigua del mismo archivo. |
| `/` (la página) | Primero la red (`primeroRed`) | Patafiel intenta obtener la versión actualizada de la página. Si no hay conexión, el Service Worker utiliza la copia almacenada para que la aplicación pueda abrir. |
| Lecturas de Supabase | Primero la red (`primeroRed`) | Las solicitudes de cuidado, los datos de las mascotas y los comprobantes pueden cambiar. Por eso se consulta primero Supabase y, si falla la red, se intenta recuperar una respuesta GET guardada anteriormente. |
| Escrituras | Directamente a la red, sin caché | Operaciones como cancelar una solicitud utilizan peticiones que modifican información. El Service Worker no intercepta las peticiones distintas de GET, evitando presentar un cambio como exitoso cuando no se ha confirmado en Supabase. |


**Control de versiones del Service Worker**

En Patafiel se utiliza `clients.claim()` dentro del evento `activate` para que el Service Worker recién activado pueda tomar el control de las páginas abiertas que estén dentro de su alcance, sin esperar a una navegación adicional.

Esta decisión facilita la activación de las versiones nuevas del Service Worker. Sin embargo, es necesario comprobar que los recursos utilizados por la página sean compatibles con la nueva versión.

Durante las pruebas se observó que una versión nueva permanecía esperando su activación. Se utilizó la opción `skipWaiting` de Chrome DevTools para continuar con la comprobación. No se agregó una llamada automática a `skipWaiting()` en el código.

### D3 · Lo que ve el usuario sin red

**1. Con una sola visita, ¿qué ve sin red? ¿Por qué?**

Después de borrar los datos del sitio, acceder a Patafiel con internet e iniciar sesión, se activó el modo Offline y se recargó la aplicación.

Patafiel abrió correctamente, pero mostró el mensaje: "No se pudo validar la sesión. Revisa tu conexión".

Esto ocurrió porque el evento `install` almacenó los archivos necesarios para abrir la interfaz, pero las consultas realizadas durante la primera visita no quedaron todas disponibles como respuestas reutilizables mediante `fetch`.

Por lo tanto, la aplicación pudo abrir sin internet, aunque no consiguió validar la sesión para mostrar las solicitudes de cuidado.

**2. ¿Qué pasa si intenta escribir sin red? ¿Por qué está bien esta semana?**

Se intentó cancelar la solicitud #10 de Tommy mientras Chrome estaba en modo Offline.

Patafiel mostró el mensaje: "Error de conexión con Supabase. No se actualizó la solicitud en pantalla; verifica el estado antes de reintentar".

La solicitud continuó mostrando el estado "Pendiente de pago".

Esto sucede porque las operaciones de escritura no se responden desde la caché del Service Worker. Deben comunicarse con Supabase para confirmar que los cambios se realizaron correctamente.

Este comportamiento es adecuado para la semana 13, ya que el almacenamiento de operaciones pendientes y su sincronización al recuperar internet corresponden a la semana 14.

**3. ¿Qué ocurre al cerrar sesión, cortar la red y recargar? ¿Qué pasaría en una computadora compartida?**

Se cerró la sesión de Patafiel mientras existía conexión. Después se activó Offline y se recargó la aplicación.

La página abrió correctamente y mostró el formulario "Iniciar sesión", sin presentar el listado de solicitudes ni el detalle de los registros anteriores.

Esto ocurre porque al cerrar sesión se limpia el estado de autenticación y las variables que contienen las solicitudes y el detalle en la interfaz.

Sin embargo, las respuestas GET almacenadas anteriormente por el evento `fetch` pueden permanecer en Cache Storage, aunque ya no aparezcan en pantalla.

En una computadora compartida, esto representa un riesgo de privacidad, porque podrían conservarse copias de información de solicitudes de cuidado después de cerrar sesión.

Por esta razón, sería recomendable implementar una estrategia para eliminar las respuestas sensibles almacenadas en caché al cerrar sesión, sin eliminar los archivos necesarios para abrir la aplicación.


### D4 · Fecha de los datos guardados

**1. ¿Por qué se decidió mostrar la fecha de la copia?**

Se decidió incorporar un aviso que informe al usuario cuándo Patafiel está utilizando información almacenada previamente en lugar de datos actualizados desde Supabase.

Esta funcionalidad permite identificar que las solicitudes mostradas pueden no reflejar los cambios más recientes realizados por otros usuarios.

La fecha y hora corresponden al momento en que se obtuvo y guardó la respuesta, no al momento en que se muestra nuevamente.

**2. ¿Cómo se obtiene y comunica la fecha?**

En `public/sw.js`, la función `traerYGuardar()` utiliza `new Date().toISOString()` para registrar la fecha y hora de cada respuesta correcta.

La información se almacena junto con la respuesta mediante la cabecera `X-Patafiel-Guardado`.

Cuando falla una consulta GET y existe una copia disponible, el Service Worker recupera esa fecha y envía un mensaje a la aplicación utilizando `postMessage()`.

En `src/App.svelte`, se escucha el mensaje `PATAFIEL_ESTADO_COPIA` y se muestra un aviso mediante un elemento con `role="status"`.

Este mecanismo permite comunicar el origen de los datos sin modificar la estructura de las respuestas de Supabase.

**3. ¿Qué ocurre cuando vuelve la conexión?**

Cuando el usuario recupera internet y actualiza las solicitudes, el Service Worker intenta obtener una respuesta nueva desde Supabase.

Si la consulta se completa correctamente, se informa a la aplicación que los datos provienen de la red y se elimina el aviso de copia guardada.

Durante las pruebas se comprobó que el aviso apareció en modo Offline y desapareció después de recuperar la conexión.

**4. ¿Qué limitaciones presenta esta implementación?**

El aviso funciona cuando existe una sesión activa y una respuesta GET previamente almacenada.

Si el usuario recarga completamente Patafiel sin internet, la validación de sesión puede fallar y evitar que se muestre el listado.

Además, las respuestas almacenadas pueden contener información sensible, por lo que sería recomendable implementar una estrategia de limpieza de caché asociada al cierre de sesión.

La implementación no permite guardar operaciones de escritura para sincronizarlas posteriormente.


**5. ¿Qué archivos se modificaron para implementar el reto?**

Los archivos principales modificados fueron:

- `public/sw.js`: se incorporó el registro de la fecha de guardado mediante la cabecera `X-Patafiel-Guardado` y la comunicación con la página utilizando `postMessage()`.
- `src/App.svelte`: se agregó la recepción del mensaje `PATAFIEL_ESTADO_COPIA` y la presentación del aviso con `role="status"`.

Adicionalmente, se actualizaron los siguientes archivos de documentación:

- `docs/taller13/reto.md`: descripción de la implementación, pruebas y resultados.
- `docs/decisiones.md`: justificación de las decisiones técnicas.
- `docs/taller13/capturas/reto_sin_red.png`: evidencia del aviso sin conexión.
- `docs/taller13/capturas/reto_con_red.png`: evidencia de la aplicación al recuperar internet.

No fue necesario instalar bibliotecas adicionales.
