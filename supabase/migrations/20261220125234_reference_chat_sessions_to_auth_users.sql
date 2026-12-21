ALTER TABLE public.chat_sessions
DROP CONSTRAINT chat_sessions_user_id_fkey;

ALTER TABLE public.chat_sessions
ADD CONSTRAINT chat_sessions_user_id_fkey
FOREIGN KEY (user_id)
REFERENCES auth.users (id)
ON DELETE CASCADE;
