-- PATAFIEL - Actualizacion del formulario profesional de cuidadores
-- Aplica DESPUES del script 01_registro_perfiles.sql ya ejecutado.
-- No borra registros ni recrea el trigger. Guarda identidad en un esquema NO expuesto por la API.
-- ATENCION: usar solo datos ficticios en pruebas. Antes de solicitar cedulas reales,
-- completar una revision de privacidad y evitar su persistencia en auth.user_metadata.
BEGIN;

-- La tarifa se propone por solicitud, no al crear la cuenta.
ALTER TABLE public.cuidadores ALTER COLUMN tarifa_diaria DROP NOT NULL;

-- Nuevas respuestas; se agregan sin modificar los cuidadores actuales.
ALTER TABLE public.cuidadores
  ADD COLUMN IF NOT EXISTS experiencia_previa boolean,
  ADD COLUMN IF NOT EXISTS experiencia_rango text,
  ADD COLUMN IF NOT EXISTS sigue_indicaciones boolean,
  ADD COLUMN IF NOT EXISTS reporta_incidentes boolean,
  ADD COLUMN IF NOT EXISTS referencia_disponible boolean,
  ADD COLUMN IF NOT EXISTS motivo text,
  ADD COLUMN IF NOT EXISTS acepta_normas boolean;

-- Datos personales privados: no están disponibles en el API publico.
CREATE SCHEMA IF NOT EXISTS patafiel_privado;
REVOKE ALL ON SCHEMA patafiel_privado FROM PUBLIC, anon, authenticated;
CREATE TABLE IF NOT EXISTS patafiel_privado.identidad_cuidador (
  auth_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  cedula text NOT NULL CHECK (cedula ~ '^[0-9]{10}$'),
  fecha_nacimiento date NOT NULL,
  creado_en timestamptz NOT NULL DEFAULT now()
);
REVOKE ALL ON patafiel_privado.identidad_cuidador FROM PUBLIC, anon, authenticated;

-- Actualiza la función que instaló la migración 01. El trigger existente seguirá usándola.
CREATE OR REPLACE FUNCTION public.patafiel_al_crear_usuario()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_meta jsonb := coalesce(NEW.raw_user_meta_data, '{}'::jsonb);
  v_rol text := coalesce(v_meta->>'rol', 'cliente');
  v_nombre text := btrim(coalesce(v_meta->>'nombre', ''));
  v_telefono text := btrim(coalesce(v_meta->>'telefono', ''));
  v_ciudad text := btrim(coalesce(v_meta->>'ciudad', ''));
  v_zona text := btrim(coalesce(v_meta->>'zona', ''));
  v_cedula text := btrim(coalesce(v_meta->>'cedula', ''));
  v_fecha text := coalesce(v_meta->>'fecha_nacimiento', '');
  v_nacimiento date;
  v_experiencia_rango text := coalesce(v_meta->>'experiencia_rango', '');
  v_descripcion text := btrim(coalesce(v_meta->>'descripcion', ''));
  v_motivo text := btrim(coalesce(v_meta->>'motivo', ''));
  v_tamanos text := coalesce(v_meta->>'tamanos_perros', '');
  v_servicios text := coalesce(v_meta->>'modalidad', '');
  v_usuario_id bigint;
BEGIN
  IF v_rol NOT IN ('cliente', 'cuidador') THEN
    RAISE EXCEPTION 'Tipo de cuenta no valido';
  END IF;
  IF char_length(v_nombre) < 2 OR char_length(v_telefono) < 7 OR v_ciudad = '' THEN
    RAISE EXCEPTION 'Datos personales incompletos';
  END IF;

  IF v_rol = 'cuidador' THEN
    IF v_cedula !~ '^[0-9]{10}$' OR v_fecha !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN
      RAISE EXCEPTION 'Cedula o fecha de nacimiento invalidas';
    END IF;
    v_nacimiento := v_fecha::date;
    IF v_nacimiento > current_date - INTERVAL '18 years' THEN
      RAISE EXCEPTION 'El cuidador debe ser mayor de edad';
    END IF;
    IF v_experiencia_rango NOT IN ('sin_experiencia','menos_1','de_1_a_3','mas_3')
       OR v_zona = '' OR v_tamanos = '' OR v_servicios = '' OR char_length(v_descripcion) < 15
       OR char_length(v_motivo) < 15
       OR coalesce(v_meta->>'sigue_indicaciones','false') <> 'true'
       OR coalesce(v_meta->>'reporta_incidentes','false') <> 'true'
       OR coalesce(v_meta->>'acepta_normas','false') <> 'true'
    THEN
      RAISE EXCEPTION 'Completa las preguntas de experiencia y compromiso';
    END IF;
  END IF;

  INSERT INTO public.usuarios (auth_id, nombre, correo, telefono, rol, ciudad)
  VALUES (NEW.id, v_nombre, lower(NEW.email), v_telefono, v_rol, v_ciudad)
  RETURNING id INTO v_usuario_id;

  IF v_rol = 'cuidador' THEN
    INSERT INTO public.cuidadores (
      usuario_id, documento_identidad, tarifa_diaria, zona_cobertura,
      verificado, estado_disponibilidad, experiencia_anios,
      tamanos_perros, modalidad, descripcion, experiencia_previa,
      experiencia_rango, sigue_indicaciones, reporta_incidentes,
      referencia_disponible, motivo, acepta_normas
    ) VALUES (
      v_usuario_id, 'PENDIENTE-' || NEW.id::text, NULL, v_zona,
      false, 'inactivo', NULL, v_tamanos, v_servicios, v_descripcion,
      coalesce(v_meta->>'experiencia_previa','false') = 'true',
      v_experiencia_rango, true, true,
      coalesce(v_meta->>'referencia_disponible','false') = 'true',
      v_motivo, true
    );

    INSERT INTO patafiel_privado.identidad_cuidador (auth_id, cedula, fecha_nacimiento)
    VALUES (NEW.id, v_cedula, v_nacimiento);
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.patafiel_al_crear_usuario() FROM PUBLIC, anon, authenticated;
COMMIT;

-- Lecturas de verificación opcionales, sin datos sensibles:
SELECT column_name, is_nullable
FROM information_schema.columns
WHERE table_schema='public' AND table_name='cuidadores'
  AND column_name IN ('tarifa_diaria','experiencia_rango','motivo')
ORDER BY column_name;

SELECT count(*) AS registros_identidad_cuidadores
FROM patafiel_privado.identidad_cuidador;
