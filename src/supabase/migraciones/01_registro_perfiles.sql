-- PATAFIEL · Registro automático de clientes y cuidadores
-- Basado en el esquema exportado el 04-12-2026.
-- Ejecutar SOLO en el proyecto Supabase correcto y después de hacer copia de seguridad.
-- No borra tablas, usuarios ni solicitudes; agrega columnas y una automatización de alta.
-- IMPORTANTE: el campo documento_identidad queda PENDIENTE para nuevos cuidadores.

BEGIN;

-- Evita que inserciones simultáneas cambien el máximo de los IDs durante la adaptación.
LOCK TABLE public.usuarios, public.cuidadores IN ACCESS EXCLUSIVE MODE;

-- Datos de registro que ya pide el formulario web.
ALTER TABLE public.usuarios
  ADD COLUMN IF NOT EXISTS ciudad text;

ALTER TABLE public.cuidadores
  ADD COLUMN IF NOT EXISTS experiencia_anios integer,
  ADD COLUMN IF NOT EXISTS tamanos_perros text,
  ADD COLUMN IF NOT EXISTS modalidad text,
  ADD COLUMN IF NOT EXISTS descripcion text,
  ADD COLUMN IF NOT EXISTS estado_disponibilidad text NOT NULL DEFAULT 'inactivo';

-- Agrega restricciones seguras sin alterar las filas anteriores.
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'patafiel_disponibilidad_valida' AND conrelid = 'public.cuidadores'::regclass) THEN
    ALTER TABLE public.cuidadores ADD CONSTRAINT patafiel_disponibilidad_valida
      CHECK (estado_disponibilidad IN ('activo', 'inactivo', 'ocupado'));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'patafiel_experiencia_valida' AND conrelid = 'public.cuidadores'::regclass) THEN
    ALTER TABLE public.cuidadores ADD CONSTRAINT patafiel_experiencia_valida
      CHECK (experiencia_anios IS NULL OR experiencia_anios BETWEEN 0 AND 80);
  END IF;
END $$;

-- En el CSV las columnas id no tenían valor predeterminado. Si no son IDENTITY,
-- añade un generador sin cambiar los IDs existentes ni los que ya tengan una secuencia.
DO $$
DECLARE
  t text;
  seq_name text;
  identidad text;
  defecto text;
  ultimo bigint;
BEGIN
  FOR t, seq_name IN
    SELECT x.tabla, x.secuencia FROM (
      VALUES ('usuarios', 'patafiel_usuarios_id_seq'),
             ('cuidadores', 'patafiel_cuidadores_id_seq')
    ) AS x(tabla, secuencia)
  LOOP
    SELECT identity_generation, column_default INTO identidad, defecto
      FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = t AND column_name = 'id';
    IF identidad IS NULL AND defecto IS NULL THEN
      EXECUTE format('CREATE SEQUENCE IF NOT EXISTS public.%I AS bigint', seq_name);
      EXECUTE format('SELECT COALESCE(MAX(id), 0) FROM public.%I', t) INTO ultimo;
      PERFORM setval(format('public.%I', seq_name)::regclass, GREATEST(ultimo + 1, 1), false);
      EXECUTE format('ALTER TABLE public.%I ALTER COLUMN id SET DEFAULT nextval(%L::regclass)',
                     t, 'public.' || seq_name);
      EXECUTE format('ALTER SEQUENCE public.%I OWNED BY public.%I.id', seq_name, t);
    END IF;
  END LOOP;
END $$;

-- Este trigger es quien genera ambos registros al crear una cuenta en Supabase Auth.
-- Se ejecuta con permisos de su propietario y NO confía en datos verificados por el cliente.
CREATE OR REPLACE FUNCTION public.patafiel_al_crear_usuario()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_rol text := COALESCE(NEW.raw_user_meta_data->>'rol', 'cliente');
  v_nombre text := btrim(COALESCE(NEW.raw_user_meta_data->>'nombre', ''));
  v_telefono text := btrim(COALESCE(NEW.raw_user_meta_data->>'telefono', ''));
  v_ciudad text := btrim(COALESCE(NEW.raw_user_meta_data->>'ciudad', ''));
  v_zona text := btrim(COALESCE(NEW.raw_user_meta_data->>'zona', ''));
  v_descripcion text := btrim(COALESCE(NEW.raw_user_meta_data->>'descripcion', ''));
  v_tarifa_texto text := btrim(COALESCE(NEW.raw_user_meta_data->>'tarifa_referencial', ''));
  v_experiencia_texto text := btrim(COALESCE(NEW.raw_user_meta_data->>'experiencia_anios', '0'));
  v_tarifa numeric;
  v_usuario_id bigint;
BEGIN
  IF v_rol NOT IN ('cliente', 'cuidador') THEN
    RAISE EXCEPTION 'Tipo de cuenta no válido';
  END IF;
  IF char_length(v_nombre) < 2 OR char_length(v_telefono) < 7 THEN
    RAISE EXCEPTION 'Nombre o teléfono incompleto';
  END IF;
  INSERT INTO public.usuarios(auth_id, nombre, correo, telefono, rol, ciudad)
  VALUES (NEW.id, v_nombre, lower(NEW.email), v_telefono, v_rol, NULLIF(v_ciudad, ''))
  RETURNING id INTO v_usuario_id;

  IF v_rol = 'cuidador' THEN
    IF v_zona = '' OR v_descripcion = '' OR v_tarifa_texto !~ '^[0-9]+([.][0-9]{1,2})?$' THEN
      RAISE EXCEPTION 'Completa los datos profesionales del cuidador';
    END IF;
    v_tarifa := v_tarifa_texto::numeric;
    INSERT INTO public.cuidadores(
      usuario_id, documento_identidad, tarifa_diaria, zona_cobertura,
      verificado, estado_disponibilidad, experiencia_anios,
      tamanos_perros, modalidad, descripcion
    ) VALUES (
      v_usuario_id,
      'PENDIENTE-' || NEW.id::text, -- identificador técnico, NO un documento real
      v_tarifa, v_zona, false, 'inactivo',
      CASE WHEN v_experiencia_texto ~ '^[0-9]{1,2}$'
            THEN LEAST(v_experiencia_texto::integer, 80)
            ELSE 0 END,
      COALESCE(NULLIF(NEW.raw_user_meta_data->>'tamanos_perros', ''), 'todos'),
      COALESCE(NULLIF(NEW.raw_user_meta_data->>'modalidad', ''), 'domicilio_cliente'),
      v_descripcion
    );
  END IF;
  RETURN NEW;
END;
$$;

-- Según el CSV no existían triggers sobre auth.users. Evita duplicar el nuestro al reejecutar.
DROP TRIGGER IF EXISTS patafiel_crear_perfil ON auth.users;
CREATE TRIGGER patafiel_crear_perfil
  AFTER INSERT ON auth.users
  FOR EACH ROW EXECUTE FUNCTION public.patafiel_al_crear_usuario();
REVOKE ALL ON FUNCTION public.patafiel_al_crear_usuario() FROM PUBLIC, anon, authenticated;

-- Leer el perfil propio del cuidador sin abrir acceso a registros ajenos no verificados.
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname='public' AND tablename='cuidadores'
      AND policyname='PATAFIEL leer cuidador propio'
  ) THEN
    CREATE POLICY "PATAFIEL leer cuidador propio"
      ON public.cuidadores FOR SELECT TO authenticated
      USING (usuario_id IN (
        SELECT u.id FROM public.usuarios u WHERE u.auth_id = (SELECT auth.uid())
      ));
  END IF;
END $$;

-- El usuario sólo puede ajustar su disponibilidad desde esta función controlada.
-- No puede marcarse como verificado ni pasar de ocupado a activo manualmente.
CREATE OR REPLACE FUNCTION public.patafiel_cambiar_disponibilidad(p_activo boolean)
RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_cuidador_id bigint;
  v_estado text;
  v_nuevo_estado text;
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'Debes iniciar sesión';
  END IF;
  SELECT c.id, c.estado_disponibilidad INTO v_cuidador_id, v_estado
  FROM public.cuidadores c
  JOIN public.usuarios u ON u.id = c.usuario_id
  WHERE u.auth_id = (SELECT auth.uid()) AND u.rol = 'cuidador'
  FOR UPDATE OF c;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'No existe un perfil de cuidador para esta cuenta';
  END IF;
  IF v_estado = 'ocupado' THEN
    RAISE EXCEPTION 'Finaliza el servicio en curso antes de cambiar disponibilidad';
  END IF;
  v_nuevo_estado := CASE WHEN p_activo THEN 'activo' ELSE 'inactivo' END;
  UPDATE public.cuidadores
    SET estado_disponibilidad = v_nuevo_estado
    WHERE id = v_cuidador_id;
  RETURN v_nuevo_estado;
END;
$$;
REVOKE ALL ON FUNCTION public.patafiel_cambiar_disponibilidad(boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.patafiel_cambiar_disponibilidad(boolean) TO authenticated;

COMMIT;

-- Al terminar, comprobar columnas, trigger y políticas en la consola (consulta de solo lectura):
SELECT t.tgname AS trigger_registro
FROM pg_trigger t
WHERE t.tgrelid = 'auth.users'::regclass
  AND NOT t.tgisinternal;

SELECT table_name, column_name, column_default, is_identity
FROM information_schema.columns
WHERE table_schema = 'public' AND table_name IN ('usuarios','cuidadores')
  AND column_name IN ('id','ciudad','estado_disponibilidad')
ORDER BY table_name,column_name;
