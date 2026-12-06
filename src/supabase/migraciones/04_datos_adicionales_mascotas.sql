-- PATAFIEL | Mis perros V10: datos cotidianos del perro
-- Ejecutar antes de instalar el nuevo MisPerros.svelte.
-- Migracion aditiva e idempotente: conserva perros, fotos, RLS y solicitudes previas.
-- No introduce valores inventados; los registros anteriores quedan con NULL.
BEGIN;

ALTER TABLE public.mascotas
  ADD COLUMN IF NOT EXISTS sexo text,
  ADD COLUMN IF NOT EXISTS nivel_energia text,
  ADD COLUMN IF NOT EXISTS personalidad text,
  ADD COLUMN IF NOT EXISTS convivencia_perros text;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.mascotas'::regclass AND conname='patafiel_mascotas_sexo_valido') THEN
    ALTER TABLE public.mascotas ADD CONSTRAINT patafiel_mascotas_sexo_valido
      CHECK (sexo IS NULL OR sexo IN ('macho','hembra'));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.mascotas'::regclass AND conname='patafiel_mascotas_energia_valida') THEN
    ALTER TABLE public.mascotas ADD CONSTRAINT patafiel_mascotas_energia_valida
      CHECK (nivel_energia IS NULL OR nivel_energia IN ('tranquilo','moderado','activo'));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.mascotas'::regclass AND conname='patafiel_mascotas_personalidad_valida') THEN
    ALTER TABLE public.mascotas ADD CONSTRAINT patafiel_mascotas_personalidad_valida
      CHECK (personalidad IS NULL OR personalidad IN ('sociable','timido','jugueton','reservado'));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.mascotas'::regclass AND conname='patafiel_mascotas_convivencia_valida') THEN
    ALTER TABLE public.mascotas ADD CONSTRAINT patafiel_mascotas_convivencia_valida
      CHECK (convivencia_perros IS NULL OR convivencia_perros IN ('si','no','depende'));
  END IF;
END $$;

COMMIT;

-- Verificacion de columnas (solo lectura):
SELECT column_name, data_type, is_nullable
FROM information_schema.columns
WHERE table_schema='public' AND table_name='mascotas'
  AND column_name IN ('sexo','nivel_energia','personalidad','convivencia_perros')
ORDER BY column_name;
