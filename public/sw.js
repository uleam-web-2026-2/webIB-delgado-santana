

const CACHE = "patafiel-v3";

const BASE = [
  "/",
  "/manifest.webmanifest",
  "/icono-192.png",
  "/icono-512.png"
];

// INSTALACIÓN
self.addEventListener("install", (e) => {
  e.waitUntil(guardarBase());
});

async function guardarBase() {
  const cache = await caches.open(CACHE);
  await cache.addAll(BASE);

  // Obtener los archivos JS y CSS generados por Vite.
  const html = await (await cache.match("/")).text();
  const archivos = html.match(/\/assets\/[^"]+/g) ?? [];

  await cache.addAll(archivos);
}

// ACTIVACIÓN
self.addEventListener("activate", (e) => {
  e.waitUntil(
    (async () => {
      const nombres = await caches.keys();

      await Promise.all(
        nombres
          .filter((n) => n.startsWith("patafiel-") && n !== CACHE)
          .map((n) => caches.delete(n))
      );

      await self.clients.claim();
    })()
  );
});

// INTERCEPTAR PETICIONES
self.addEventListener("fetch", (e) => {
  // Las escrituras van directamente a Supabase.
  if (e.request.method !== "GET") return;

  const url = new URL(e.request.url);
  // Hito 3: el pago NO se guarda en caché.
  if (url.pathname.includes("modulo-pago")) return;

  if (url.origin === self.location.origin &&
      url.pathname.startsWith("/assets/")) {
    e.respondWith(primeroCache(e.request));
  } else {
    e.respondWith(primeroRed(e.request, e));
  }
});

const igual = { ignoreVary: true };

// IDENTIFICAR LECTURAS DE SUPABASE
function esLecturaSupabase(peticion) {
  const url = new URL(peticion.url);

  return url.protocol === "https:" &&
    url.hostname.endsWith(".supabase.co") &&
    url.pathname.startsWith("/rest/v1/");
}

// COMUNICAR EL ESTADO A PATAFIEL
async function avisarPagina(evento, origen, peticion, guardado = null) {
  if (!esLecturaSupabase(peticion)) return;

  const clienteId = evento.clientId || evento.resultingClientId;

  if (!clienteId) return;

  const cliente = await self.clients.get(clienteId);

  if (!cliente) return;

  cliente.postMessage({
    tipo: "PATAFIEL_ESTADO_COPIA",
    origen,
    url: peticion.url,
    guardado
  });
}

// PRIMERO LA CACHÉ
async function primeroCache(peticion) {
  const guardada = await caches.match(peticion, igual);

  return guardada ?? traerYGuardar(peticion);
}

// PRIMERO LA RED
async function primeroRed(peticion, evento) {
  try {
    const respuesta = await traerYGuardar(peticion);

    if (respuesta.ok) {
      await avisarPagina(evento, "red", peticion);
    }

    return respuesta;

  } catch (error) {
    const guardada = await caches.match(peticion, igual);

    if (!guardada) {
      return Response.error();
    }

    // Recuperar la fecha original de guardado.
    const fecha = guardada.headers.get("X-Patafiel-Guardado");

    if (fecha) {
      await avisarPagina(evento, "cache", peticion, fecha);
    }

    return guardada;
  }
}

// DESCARGAR Y GUARDAR RESPUESTAS
async function traerYGuardar(peticion) {
  const respuesta = await fetch(peticion);

  if (respuesta.ok) {
    const headers = new Headers(respuesta.headers);

    // Fecha real de obtención de la respuesta.
    const fechaGuardado = new Date().toISOString();

    headers.set("X-Patafiel-Guardado", fechaGuardado);

    const copia = new Response(respuesta.clone().body, {
      status: respuesta.status,
      statusText: respuesta.statusText,
      headers
    });

    const cache = await caches.open(CACHE);

    await cache.put(peticion, copia);
  }

  return respuesta;
}
