-- PATAFIEL · Fase Buscar cuidadores
-- Ejecutar en Supabase SQL Editor, despues del registro de perfiles/cuidador.
-- No modifica usuarios, perros ni solicitudes existentes.
-- Expone exclusivamente datos adecuados para un catalogo de cuidadores.
-- IMPORTANTE: para las pruebas se muestran cuidadores ACTIVOS aunque sigan
-- sin verificacion; la interfaz debe indicar ese estado explicitamente.

BEGIN;

CREATE OR REPLACE FUNCTION public.patafiel_buscar_cuidadores()
RETURNS TABLE (
  cuidador_id bigint,
  nombre text,
  ciudad text,
  zona text,
  experiencia_rango text,
  experiencia_anios text,
  descripcion text,
  modalidades text,
  tamanos_perros text,
  verificado boolean
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT
    c.id::bigint AS cuidador_id,
    -- Solo el primer nombre: evita exponer el nombre completo en el catalogo.
    split_part(btrim(u.nombre), ' ', 1)::text AS nombre,
    u.ciudad::text AS ciudad,
    c.zona_cobertura::text AS zona,
    c.experiencia_rango::text AS experiencia_rango,
    c.experiencia_anios::text AS experiencia_anios,
    c.descripcion::text AS descripcion,
    c.modalidad::text AS modalidades,
    c.tamanos_perros::text AS tamanos_perros,
    c.verificado::boolean AS verificado
  FROM public.cuidadores AS c
  INNER JOIN public.usuarios AS u ON u.id = c.usuario_id
  WHERE (SELECT auth.uid()) IS NOT NULL
    AND EXISTS (
      SELECT 1 FROM public.usuarios AS cliente
      WHERE cliente.auth_id = (SELECT auth.uid())
        AND cliente.rol = 'cliente'
    )
    AND u.rol = 'cuidador'
    AND c.estado_disponibilidad = 'activo'
    AND COALESCE(btrim(c.modalidad), '') <> ''
  ORDER BY c.verificado DESC, u.nombre ASC, c.id ASC;
$$;

-- Las funciones SECURITY DEFINER no heredan automaticamente las politicas
-- RLS de sus tablas, por eso el filtro de rol y disponibilidad va dentro.
REVOKE ALL ON FUNCTION public.patafiel_buscar_cuidadores() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.patafiel_buscar_cuidadores() TO authenticated;

COMMIT;

-- Verificacion de permisos (solo lectura):
SELECT
  p.proname AS funcion,
  has_function_privilege('anon', p.oid, 'EXECUTE') AS acceso_anonimo,
  has_function_privilege('authenticated', p.oid, 'EXECUTE') AS acceso_autenticado
FROM pg_proc AS p
WHERE p.oid = 'public.patafiel_buscar_cuidadores()'::regprocedure;
