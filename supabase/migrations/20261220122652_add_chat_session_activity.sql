ALTER TABLE public.chat_sessions
ADD COLUMN updated_at timestamptz;

UPDATE public.chat_sessions
SET updated_at = COALESCE(created_at, now());

ALTER TABLE public.chat_sessions
ALTER COLUMN updated_at SET DEFAULT now(),
ALTER COLUMN updated_at SET NOT NULL;

CREATE INDEX chat_sessions_user_activity_idx
ON public.chat_sessions (user_id, updated_at DESC, id DESC);

CREATE INDEX chat_messages_session_created_idx
ON public.chat_messages (session_id, created_at, id);

CREATE OR REPLACE FUNCTION public.touch_chat_session_activity()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
BEGIN
  UPDATE public.chat_sessions
  SET updated_at = pg_catalog.now()
  WHERE id = NEW.session_id;

  RETURN NEW;
END;
$$;

CREATE TRIGGER chat_messages_update_session_activity
AFTER INSERT OR UPDATE ON public.chat_messages
FOR EACH ROW
EXECUTE FUNCTION public.touch_chat_session_activity();
