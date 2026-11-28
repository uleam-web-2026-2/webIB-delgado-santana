
# Taller 13 · Reto: Fecha de los datos guardados

## 1. Objetivo

Implementar en Patafiel un aviso que informe al usuario cuando la aplicación utiliza datos recuperados desde la caché del Service Worker.

El aviso debe mostrar la fecha y hora en que se guardó la información y desaparecer cuando se recuperen datos actualizados desde Supabase.

## 2. Implementación

### Service Worker

Se modificó el archivo `public/sw.js` para implementar la caché `patafiel-v3`.

Cuando una petición GET obtiene una respuesta correcta, la función `traerYGuardar()` registra la fecha y hora mediante `new Date().toISOString()`.

Esta información se incorpora a la respuesta almacenada utilizando la cabecera `X-Patafiel-Guardado`.

Cuando falla la conexión, la función `primeroRed()` busca una respuesta previamente guardada en Cache Storage.

Si encuentra una copia válida, el Service Worker recupera su fecha y comunica a la aplicación que se están utilizando datos almacenados.

La comunicación se realiza mediante `postMessage()`, utilizando el mensaje `PATAFIEL_ESTADO_COPIA`.

### Interfaz de Patafiel

Se modificó `src/App.svelte` para escuchar los mensajes enviados por el Service Worker.

Cuando se reciben datos desde caché, se muestra un aviso con la fecha y hora de la copia utilizada.

El aviso se presenta mediante un elemento con `role="status"`, permitiendo que las tecnologías de asistencia identifiquen la información.

Cuando Supabase vuelve a responder correctamente, el aviso desaparece.

## 3. Pruebas realizadas

### Prueba 1. Recuperación de datos sin internet

Se ejecutó Patafiel mediante `npm run build` y `npm run preview`.

Con internet disponible, se inició sesión y se consultaron las solicitudes de cuidado y el detalle de la solicitud #10.

Posteriormente, desde Chrome DevTools se seleccionó `Network → Offline`, sin recargar la página.

Al presionar "Actualizar solicitudes", Patafiel recuperó información almacenada previamente.

Se mostró el siguiente aviso:

**Sin conexión. Mostrando una copia guardada el 28/11/26, 5:08 a. m.**

La aplicación continuó mostrando el listado de solicitudes.

**Resultado:** Correcto. El aviso apareció con la fecha y hora de la copia recuperada.

**Evidencia:** `capturas/reto_sin_red.png`

### Prueba 2. Recuperación de la conexión

Se cambió la configuración de Chrome DevTools de `Offline` a `No throttling`.

Sin recargar la página, se presionó nuevamente "Actualizar solicitudes".

Supabase respondió correctamente y la aplicación actualizó la información disponible.

El aviso de copia guardada desapareció.

**Resultado:** Correcto. Patafiel dejó de mostrar el aviso al recuperar datos desde internet.

**Evidencia:** `capturas/reto_con_red.png`

## 4. Limitaciones identificadas

El aviso funciona cuando la aplicación mantiene una sesión activa y puede recuperar respuestas GET almacenadas anteriormente.

Durante las pruebas también se identificó que, al recargar completamente la aplicación sin conexión, la validación de la sesión mediante Supabase puede fallar.

Por esta razón, la prueba del aviso se realizó cambiando a Offline sin recargar la página y utilizando el botón "Actualizar solicitudes".

El mecanismo implementado no permite realizar escrituras sin conexión ni garantiza que todas las consultas estén disponibles en caché.

Adicionalmente, las respuestas guardadas pueden contener información sensible. En futuras mejoras se deberá revisar su almacenamiento y eliminación al cerrar sesión.

## 5. Conclusión

La implementación permite informar al usuario cuando Patafiel utiliza información previamente guardada.

La fecha y hora mostradas corresponden al momento en que se almacenó la respuesta, no al momento en que se recuperó.

Esto permite distinguir entre información obtenida desde Supabase y copias utilizadas cuando no existe conexión, mejorando la transparencia de la aplicación.

Las pruebas confirmaron que el aviso aparece al recuperar datos guardados y desaparece cuando vuelve a utilizarse una respuesta actualizada.


### Resumen de resultados

| Estado de conexión | Qué mostró Patafiel | Resultado |
|---|---|---|
| Con internet | Se mostraron las solicitudes obtenidas desde Supabase, sin el aviso de copia guardada. | La aplicación consultó información desde la red. |
| Sin internet | Se mostraron las solicitudes previamente almacenadas y el aviso: "Sin conexión. Mostrando una copia guardada el 28/11/26, 5:08 a. m.". | El Service Worker recuperó una respuesta GET desde Cache Storage y comunicó su fecha de guardado. |
| Al recuperar internet | Se actualizaron las solicitudes desde Supabase y desapareció el aviso de copia guardada. | La aplicación volvió a obtener información desde la red. |
