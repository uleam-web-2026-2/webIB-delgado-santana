// Solo para la página de prueba: escucha los dos eventos del contrato
// y los escribe en la lista, como lo haría la aplicación principal.
import "./modulo-pago";

const lista = document.querySelector("#eventos")!;
for (const nombre of ["pago-completado", "pago-rechazado"]) {
  document.addEventListener(nombre, (evento) => {
    const item = document.createElement("li");
    const detalle = (evento as CustomEvent).detail;
    item.textContent = nombre + ": " + JSON.stringify(detalle);
    lista.append(item);
  });
}
