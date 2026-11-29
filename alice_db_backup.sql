--
-- PostgreSQL database dump
--

\restrict SAVFfRorhOaZ0hs0uDBs7U3fume8GlKonfJQdwFxSJEtxtdjhdhKWtaju0oO97U

-- Dumped from database version 18.6
-- Dumped by pg_dump version 18.6

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: auth_provider_type; Type: TYPE; Schema: public; Owner: postgres
--

CREATE TYPE public.auth_provider_type AS ENUM (
    'email',
    'google',
    'facebook'
);


ALTER TYPE public.auth_provider_type OWNER TO postgres;

--
-- Name: day_enum; Type: TYPE; Schema: public; Owner: postgres
--

CREATE TYPE public.day_enum AS ENUM (
    'Senin',
    'Selasa',
    'Rabu',
    'Kamis',
    'Jumat',
    'Sabtu',
    'Minggu'
);


ALTER TYPE public.day_enum OWNER TO postgres;

--
-- Name: device_platform; Type: TYPE; Schema: public; Owner: postgres
--

CREATE TYPE public.device_platform AS ENUM (
    'android',
    'ios'
);


ALTER TYPE public.device_platform OWNER TO postgres;

--
-- Name: repeat_type_enum; Type: TYPE; Schema: public; Owner: postgres
--

CREATE TYPE public.repeat_type_enum AS ENUM (
    'Tidak berulang',
    'Setiap hari',
    'Setiap minggu'
);


ALTER TYPE public.repeat_type_enum OWNER TO postgres;

--
-- Name: request_status; Type: TYPE; Schema: public; Owner: postgres
--

CREATE TYPE public.request_status AS ENUM (
    'Menunggu',
    'Terhubung',
    'Ditolak'
);


ALTER TYPE public.request_status OWNER TO postgres;

--
-- Name: schedule_action; Type: TYPE; Schema: public; Owner: postgres
--

CREATE TYPE public.schedule_action AS ENUM (
    'Tambah',
    'Ubah',
    'Hapus'
);


ALTER TYPE public.schedule_action OWNER TO postgres;

--
-- Name: submission_status; Type: TYPE; Schema: public; Owner: postgres
--

CREATE TYPE public.submission_status AS ENUM (
    'Menunggu',
    'Disetujui',
    'Ditolak'
);


ALTER TYPE public.submission_status OWNER TO postgres;

--
-- Name: user_role; Type: TYPE; Schema: public; Owner: postgres
--

CREATE TYPE public.user_role AS ENUM (
    'tunanetra',
    'pendamping'
);


ALTER TYPE public.user_role OWNER TO postgres;

--
-- Name: fn_audit_trail(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_audit_trail() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_old_data JSONB := NULL;
    v_new_data JSONB := NULL;
    v_actor VARCHAR(255);
    v_record_id VARCHAR(255);
    v_pk_column VARCHAR(255);
BEGIN
    v_actor := current_setting('app.current_user_id', true);
    IF v_actor IS NULL OR v_actor = '' THEN
        v_actor := current_user;
    END IF;

    v_pk_column := TG_ARGV[0];

    IF (TG_OP = 'UPDATE') THEN
        v_old_data := to_jsonb(OLD);
        v_new_data := to_jsonb(NEW);
        
        v_record_id := v_new_data ->> v_pk_column;

        v_old_data := v_old_data - 'password' - 'session_token' - 'token';
        v_new_data := v_new_data - 'password' - 'session_token' - 'token';
        
        INSERT INTO public.audit_logs (actor, action, object_table, object_id, old_payload, new_payload)
        VALUES (v_actor, TG_OP, TG_TABLE_NAME, v_record_id, v_old_data, v_new_data);
        
        RETURN NEW;

    ELSIF (TG_OP = 'DELETE') THEN
        v_old_data := to_jsonb(OLD);
        v_record_id := v_old_data ->> v_pk_column;
        
        v_old_data := v_old_data - 'password' - 'session_token' - 'token';
        
        INSERT INTO public.audit_logs (actor, action, object_table, object_id, old_payload)
        VALUES (v_actor, TG_OP, TG_TABLE_NAME, v_record_id, v_old_data);
        
        RETURN OLD;

    ELSIF (TG_OP = 'INSERT') THEN
        v_new_data := to_jsonb(NEW);
        v_record_id := v_new_data ->> v_pk_column;
        
        v_new_data := v_new_data - 'password' - 'session_token' - 'token';
        
        INSERT INTO public.audit_logs (actor, action, object_table, object_id, new_payload)
        VALUES (v_actor, TG_OP, TG_TABLE_NAME, v_record_id, v_new_data);
        
        RETURN NEW;
    END IF;
    
    RETURN NULL;
END;
$$;


ALTER FUNCTION public.fn_audit_trail() OWNER TO postgres;

SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: audit_logs; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.audit_logs (
    log_id uuid DEFAULT gen_random_uuid() NOT NULL,
    actor character varying(255),
    action character varying(50) NOT NULL,
    object_table character varying(255) NOT NULL,
    object_id character varying(255),
    "timestamp" timestamp without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    result character varying(50) DEFAULT 'SUCCESS'::character varying NOT NULL,
    old_payload jsonb,
    new_payload jsonb,
    CONSTRAINT audit_logs_result_check CHECK (((result)::text = ANY (ARRAY[('SUCCESS'::character varying)::text, ('FAILED'::character varying)::text])))
);


ALTER TABLE public.audit_logs OWNER TO postgres;

--
-- Name: companion; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.companion (
    user_id uuid NOT NULL,
    address text,
    phone_number text
);


ALTER TABLE public.companion OWNER TO postgres;

--
-- Name: device_token; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.device_token (
    token_id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    token character varying(255) NOT NULL,
    platform public.device_platform NOT NULL,
    upload_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL
);


ALTER TABLE public.device_token OWNER TO postgres;

--
-- Name: request; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.request (
    request_id uuid DEFAULT gen_random_uuid() NOT NULL,
    visually_impaired_id uuid NOT NULL,
    companion_id uuid NOT NULL,
    status public.request_status DEFAULT 'Menunggu'::public.request_status NOT NULL,
    request_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    responded_at timestamp without time zone
);


ALTER TABLE public.request OWNER TO postgres;

--
-- Name: schedule; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.schedule (
    schedule_id uuid DEFAULT gen_random_uuid() NOT NULL,
    visually_impaired_id uuid NOT NULL,
    title character varying(255) NOT NULL,
    repeat_type public.repeat_type_enum DEFAULT 'Tidak berulang'::public.repeat_type_enum NOT NULL,
    "time" time without time zone NOT NULL,
    day public.day_enum
);


ALTER TABLE public.schedule OWNER TO postgres;

--
-- Name: schedule_request; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.schedule_request (
    schedule_request_id uuid DEFAULT gen_random_uuid() NOT NULL,
    visually_impaired_id uuid NOT NULL,
    companion_id uuid NOT NULL,
    schedule_id uuid,
    action public.schedule_action NOT NULL,
    submission_status public.submission_status DEFAULT 'Menunggu'::public.submission_status NOT NULL,
    title character varying(255),
    repeat_type public.repeat_type_enum,
    "time" time without time zone,
    day public.day_enum
);


ALTER TABLE public.schedule_request OWNER TO postgres;

--
-- Name: session; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.session (
    session_id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    session_token character varying(255) NOT NULL,
    request_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    expired_at timestamp without time zone NOT NULL
);


ALTER TABLE public.session OWNER TO postgres;

--
-- Name: user; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public."user" (
    user_id uuid DEFAULT gen_random_uuid() NOT NULL,
    role public.user_role NOT NULL,
    email character varying(100),
    password character varying(255),
    auth_provider public.auth_provider_type DEFAULT 'email'::public.auth_provider_type NOT NULL,
    name character varying(255) NOT NULL,
    provider_id character varying(255)
);


ALTER TABLE public."user" OWNER TO postgres;

--
-- Name: tes; Type: VIEW; Schema: public; Owner: postgres
--

CREATE VIEW public.tes AS
 SELECT user_id,
    role,
    name,
    auth_provider
   FROM public."user";


ALTER VIEW public.tes OWNER TO postgres;

--
-- Name: user_profile; Type: VIEW; Schema: public; Owner: postgres
--

CREATE VIEW public.user_profile AS
 SELECT user_id,
    role,
    name,
    auth_provider
   FROM public."user";


ALTER VIEW public.user_profile OWNER TO postgres;

--
-- Name: v_user_profile; Type: VIEW; Schema: public; Owner: postgres
--

CREATE VIEW public.v_user_profile AS
 SELECT user_id,
    role,
    name,
    auth_provider
   FROM public."user";


ALTER VIEW public.v_user_profile OWNER TO postgres;

--
-- Name: visually_impaired; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.visually_impaired (
    user_id uuid NOT NULL,
    latitude double precision,
    longitude double precision,
    battery_level smallint,
    last_seen_at timestamp without time zone,
    CONSTRAINT visually_impaired_battery_level_check CHECK (((battery_level >= 0) AND (battery_level <= 100)))
);


ALTER TABLE public.visually_impaired OWNER TO postgres;

--
-- Data for Name: audit_logs; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.audit_logs (log_id, actor, action, object_table, object_id, "timestamp", result, old_payload, new_payload) FROM stdin;
153582d0-b380-4991-9a22-ee8ab2672664	app_user	INSERT	user	e6e4a4c3-099e-4048-a0f1-516991ef9f02	2026-10-29 14:04:14.355645	SUCCESS	\N	{"name": "user44", "role": "pendamping", "email": "user44@gmail.com", "user_id": "e6e4a4c3-099e-4048-a0f1-516991ef9f02", "provider_id": null, "auth_provider": "email"}
9061b113-439e-4a53-84a4-06e48d916206	app_user	INSERT	session	9cd7b688-3235-4a74-82ec-91841201aac9	2026-10-29 14:04:14.377876	SUCCESS	\N	{"user_id": "e6e4a4c3-099e-4048-a0f1-516991ef9f02", "expired_at": "2026-10-30T14:04:14.37757", "request_at": "2026-10-29T14:04:14.377876", "session_id": "9cd7b688-3235-4a74-82ec-91841201aac9"}
797f5e50-9058-43b7-8bfa-e8dc13ce590f	anonymous	INSERT	user	3445eae9-707b-46c8-87bb-73adfc867172	2026-11-01 15:45:28.356982	SUCCESS	\N	{"name": "user12", "role": "pendamping", "email": "user123@gmail.com", "user_id": "3445eae9-707b-46c8-87bb-73adfc867172", "provider_id": null, "auth_provider": "email"}
e2653a99-47c8-4a69-88ce-f284c56571d3	3445eae9-707b-46c8-87bb-73adfc867172	INSERT	session	dbef8399-8227-4f73-9201-63e018c21920	2026-11-01 15:45:28.375132	SUCCESS	\N	{"user_id": "3445eae9-707b-46c8-87bb-73adfc867172", "expired_at": "2026-11-02T15:45:28.375085", "request_at": "2026-11-01T15:45:28.375132", "session_id": "dbef8399-8227-4f73-9201-63e018c21920"}
a2bd5742-d1b8-4ef7-92f0-5a3f995fd643	3445eae9-707b-46c8-87bb-73adfc867172	INSERT	session	5efa557b-bddb-4826-aba2-9f98d83eee69	2026-11-01 15:45:57.965492	SUCCESS	\N	{"user_id": "3445eae9-707b-46c8-87bb-73adfc867172", "expired_at": "2026-11-02T15:45:57.965383", "request_at": "2026-11-01T15:45:57.965492", "session_id": "5efa557b-bddb-4826-aba2-9f98d83eee69"}
2401d693-4594-4d57-a81f-6e1441116c8d	3445eae9-707b-46c8-87bb-73adfc867172	LOGIN	user	3445eae9-707b-46c8-87bb-73adfc867172	2026-11-01 15:45:57.980502	SUCCESS	\N	\N
fe59eff6-8228-41a0-bd3a-44e36b4ae837	3445eae9-707b-46c8-87bb-73adfc867172	INSERT	session	ff03c564-a43c-44b3-a733-a1ff535ffe21	2026-11-01 15:55:15.083928	SUCCESS	\N	{"user_id": "3445eae9-707b-46c8-87bb-73adfc867172", "expired_at": "2026-11-02T15:55:15.083855", "request_at": "2026-11-01T15:55:15.083928", "session_id": "ff03c564-a43c-44b3-a733-a1ff535ffe21"}
b8de0dc6-40ba-43d9-933f-e5c3d5523542	3445eae9-707b-46c8-87bb-73adfc867172	LOGIN	user	3445eae9-707b-46c8-87bb-73adfc867172	2026-11-01 15:55:15.091172	SUCCESS	\N	\N
a5e8bb15-23af-4b87-b2c6-00a176e85d42	anonymous	INSERT	user	633924c1-2617-447d-9eb6-384616f36685	2026-11-01 15:57:45.60364	SUCCESS	\N	{"name": "Uji Profil", "role": "pendamping", "email": "uji.profil.1793523465@example.com", "user_id": "633924c1-2617-447d-9eb6-384616f36685", "provider_id": null, "auth_provider": "email"}
1b8fc78a-3b28-4b34-976a-90e51a768c84	633924c1-2617-447d-9eb6-384616f36685	INSERT	session	22800148-e7e4-4597-972a-68e3e29e6013	2026-11-01 15:57:45.618802	SUCCESS	\N	{"user_id": "633924c1-2617-447d-9eb6-384616f36685", "expired_at": "2026-11-02T15:57:45.618745", "request_at": "2026-11-01T15:57:45.618802", "session_id": "22800148-e7e4-4597-972a-68e3e29e6013"}
7f16287b-0a13-414f-a29c-2330df1e6d3b	633924c1-2617-447d-9eb6-384616f36685	UPDATE	user	633924c1-2617-447d-9eb6-384616f36685	2026-11-01 15:57:49.118016	SUCCESS	{"name": "Uji Profil", "role": "pendamping", "email": "uji.profil.1793523465@example.com", "user_id": "633924c1-2617-447d-9eb6-384616f36685", "provider_id": null, "auth_provider": "email"}	{"name": "Uji Profil Baru", "role": "pendamping", "email": "uji.profil.1793523465@example.com", "user_id": "633924c1-2617-447d-9eb6-384616f36685", "provider_id": null, "auth_provider": "email"}
b46bdee0-9aa5-462a-b702-1ad2f2684b80	anonymous	INSERT	user	445a6b08-6ac6-4227-ba51-04363ebccbec	2026-11-01 15:57:49.444353	SUCCESS	\N	{"name": "Tunanetra Uji", "role": "tunanetra", "email": "tunanetra.uji@example.com", "user_id": "445a6b08-6ac6-4227-ba51-04363ebccbec", "provider_id": null, "auth_provider": "email"}
f73ebc0b-c839-4061-b5f4-8bc342336fcd	445a6b08-6ac6-4227-ba51-04363ebccbec	INSERT	session	54a49ff7-66e1-4ef5-aa88-4fe442ae8862	2026-11-01 15:57:49.452494	SUCCESS	\N	{"user_id": "445a6b08-6ac6-4227-ba51-04363ebccbec", "expired_at": "2026-11-02T15:57:49.452454", "request_at": "2026-11-01T15:57:49.452494", "session_id": "54a49ff7-66e1-4ef5-aa88-4fe442ae8862"}
8023b967-d877-4d41-95a6-01c495eb03e3	app_user	DELETE	user	633924c1-2617-447d-9eb6-384616f36685	2026-11-01 15:57:57.113084	SUCCESS	{"name": "Uji Profil Baru", "role": "pendamping", "email": "uji.profil.1793523465@example.com", "user_id": "633924c1-2617-447d-9eb6-384616f36685", "provider_id": null, "auth_provider": "email"}	\N
1dbc2cdc-f648-44ee-86c2-d3e7a7ff6110	app_user	DELETE	user	445a6b08-6ac6-4227-ba51-04363ebccbec	2026-11-01 15:57:57.113084	SUCCESS	{"name": "Tunanetra Uji", "role": "tunanetra", "email": "tunanetra.uji@example.com", "user_id": "445a6b08-6ac6-4227-ba51-04363ebccbec", "provider_id": null, "auth_provider": "email"}	\N
06986805-32fe-4846-b3cf-b1b1d8cd590c	postgres	DELETE	session	22800148-e7e4-4597-972a-68e3e29e6013	2026-11-01 15:57:57.113084	SUCCESS	{"user_id": "633924c1-2617-447d-9eb6-384616f36685", "expired_at": "2026-11-02T15:57:45.618745", "request_at": "2026-11-01T15:57:45.618802", "session_id": "22800148-e7e4-4597-972a-68e3e29e6013"}	\N
f60002c3-f7e5-44dd-90f1-e855da7bdfaf	postgres	DELETE	session	54a49ff7-66e1-4ef5-aa88-4fe442ae8862	2026-11-01 15:57:57.113084	SUCCESS	{"user_id": "445a6b08-6ac6-4227-ba51-04363ebccbec", "expired_at": "2026-11-02T15:57:49.452454", "request_at": "2026-11-01T15:57:49.452494", "session_id": "54a49ff7-66e1-4ef5-aa88-4fe442ae8862"}	\N
ff2a2e1c-2ce4-445e-843a-68e18cae27f1	69fe7760-540b-4280-a245-c24ff4e1eaff	INSERT	session	7ded7f93-8d3e-487c-a09e-8c9bf2a3bf68	2026-11-01 15:58:56.189921	SUCCESS	\N	{"user_id": "69fe7760-540b-4280-a245-c24ff4e1eaff", "expired_at": "2026-11-02T15:58:56.18979", "request_at": "2026-11-01T15:58:56.189921", "session_id": "7ded7f93-8d3e-487c-a09e-8c9bf2a3bf68"}
c9d5091d-fa9d-4f1d-a74b-c120c7d0a824	69fe7760-540b-4280-a245-c24ff4e1eaff	LOGIN	user	69fe7760-540b-4280-a245-c24ff4e1eaff	2026-11-01 15:58:56.201279	SUCCESS	\N	\N
ada10747-cb8f-4cfe-a0ee-8ebc930d1fbd	app_user	DELETE	session	7ded7f93-8d3e-487c-a09e-8c9bf2a3bf68	2026-11-01 15:59:39.423456	SUCCESS	{"user_id": "69fe7760-540b-4280-a245-c24ff4e1eaff", "expired_at": "2026-11-02T15:58:56.18979", "request_at": "2026-11-01T15:58:56.189921", "session_id": "7ded7f93-8d3e-487c-a09e-8c9bf2a3bf68"}	\N
a2804f75-f845-4c22-a263-7551f51e7856	anonymous	INSERT	user	ace5a7c2-6ecf-46bc-be8f-dcb81fcd1973	2026-11-01 16:06:24.616217	SUCCESS	\N	{"name": "firgi", "role": "pendamping", "email": "firgi@gmail.com", "user_id": "ace5a7c2-6ecf-46bc-be8f-dcb81fcd1973", "provider_id": null, "auth_provider": "email"}
7d164916-bb51-462e-a5fc-dc589998868d	ace5a7c2-6ecf-46bc-be8f-dcb81fcd1973	INSERT	session	1d0a18c9-d0e5-4b65-9f2a-73cdaa7c1d9d	2026-11-01 16:06:24.631	SUCCESS	\N	{"user_id": "ace5a7c2-6ecf-46bc-be8f-dcb81fcd1973", "expired_at": "2026-11-02T16:06:24.630969", "request_at": "2026-11-01T16:06:24.631", "session_id": "1d0a18c9-d0e5-4b65-9f2a-73cdaa7c1d9d"}
2720711e-75ef-47d4-8c7a-a134aa94a58b	anonymous	INSERT	user	13a92b25-5a60-4349-88b4-410eb7064c67	2026-11-01 16:23:13.667314	SUCCESS	\N	{"name": "Uji Enkripsi", "role": "pendamping", "email": "uji.enkripsi.1793524993@example.com", "user_id": "13a92b25-5a60-4349-88b4-410eb7064c67", "provider_id": null, "auth_provider": "email"}
2b4a72b4-1971-466d-9cde-9e6567732b65	13a92b25-5a60-4349-88b4-410eb7064c67	INSERT	session	c3f228cd-c646-436f-bbb6-4044dab2c34a	2026-11-01 16:23:13.703448	SUCCESS	\N	{"user_id": "13a92b25-5a60-4349-88b4-410eb7064c67", "expired_at": "2026-11-02T16:23:13.703396", "request_at": "2026-11-01T16:23:13.703448", "session_id": "c3f228cd-c646-436f-bbb6-4044dab2c34a"}
ae93e317-39df-4ae9-81e0-9b70173ec900	13a92b25-5a60-4349-88b4-410eb7064c67	UPDATE	user	13a92b25-5a60-4349-88b4-410eb7064c67	2026-11-01 16:23:22.022782	SUCCESS	{"name": "Uji Enkripsi", "role": "pendamping", "email": "uji.enkripsi.1793524993@example.com", "user_id": "13a92b25-5a60-4349-88b4-410eb7064c67", "provider_id": null, "auth_provider": "email"}	{"name": "Uji Enkripsi Baru", "role": "pendamping", "email": "uji.enkripsi.1793524993@example.com", "user_id": "13a92b25-5a60-4349-88b4-410eb7064c67", "provider_id": null, "auth_provider": "email"}
c06ed1a0-36de-4074-90ea-3656a77cf1c6	app_user	DELETE	user	13a92b25-5a60-4349-88b4-410eb7064c67	2026-11-01 16:23:35.87159	SUCCESS	{"name": "Uji Enkripsi Baru", "role": "pendamping", "email": "uji.enkripsi.1793524993@example.com", "user_id": "13a92b25-5a60-4349-88b4-410eb7064c67", "provider_id": null, "auth_provider": "email"}	\N
7d4972fc-7fd8-4a5e-823d-1ab20a098d1c	postgres	DELETE	session	c3f228cd-c646-436f-bbb6-4044dab2c34a	2026-11-01 16:23:35.87159	SUCCESS	{"user_id": "13a92b25-5a60-4349-88b4-410eb7064c67", "expired_at": "2026-11-02T16:23:13.703396", "request_at": "2026-11-01T16:23:13.703448", "session_id": "c3f228cd-c646-436f-bbb6-4044dab2c34a"}	\N
d930cbd4-046c-4d2a-905b-2da4489c419b	app_user	DELETE	schedule_request	c6db4cbc-ad38-425f-ab95-7564c728cf42	2026-11-01 16:28:36.550398	SUCCESS	{"day": "Kamis", "time": null, "title": null, "action": "Ubah", "repeat_type": null, "schedule_id": "ec7a21ea-b3a7-444f-ad97-56e3687f2524", "companion_id": "69fe7760-540b-4280-a245-c24ff4e1eaff", "submission_status": "Menunggu", "schedule_request_id": "c6db4cbc-ad38-425f-ab95-7564c728cf42", "visually_impaired_id": "2bc00837-83e9-40b1-bd97-c3ae4f217012"}	\N
849471a5-efce-470b-a0ea-0cff1297ff17	app_user	DELETE	schedule	ec7a21ea-b3a7-444f-ad97-56e3687f2524	2026-11-01 16:28:36.550398	SUCCESS	{"day": "Jumat", "time": "10:00:00", "title": "Kontrol dokter", "repeat_type": "Tidak berulang", "schedule_id": "ec7a21ea-b3a7-444f-ad97-56e3687f2524", "visually_impaired_id": "2bc00837-83e9-40b1-bd97-c3ae4f217012"}	\N
56393de3-0181-49c9-8302-b3980ff0ad48	app_user	DELETE	session	c2218763-6570-4c31-850a-72943f9a6cdf	2026-11-01 16:28:36.550398	SUCCESS	{"user_id": "69fe7760-540b-4280-a245-c24ff4e1eaff", "expired_at": "2026-10-29T16:45:59.604736", "request_at": "2026-10-28T16:45:59.60516", "session_id": "c2218763-6570-4c31-850a-72943f9a6cdf"}	\N
4f056426-7dd7-4fae-b409-2da54a2f1d9d	app_user	DELETE	session	02bdbe32-e1ee-4fa3-a672-16bb0515e739	2026-11-01 16:28:36.550398	SUCCESS	{"user_id": "b41177e3-3544-41fe-b248-e7d23e35ec74", "expired_at": "2026-10-29T16:45:59.667211", "request_at": "2026-10-28T16:45:59.667284", "session_id": "02bdbe32-e1ee-4fa3-a672-16bb0515e739"}	\N
4674ec42-d05d-4faa-b84c-3aa088959589	app_user	DELETE	session	1c383991-694e-4a98-883d-b44d1f161da3	2026-11-01 16:28:36.550398	SUCCESS	{"user_id": "69fe7760-540b-4280-a245-c24ff4e1eaff", "expired_at": "2026-10-29T17:13:39.703289", "request_at": "2026-10-28T17:13:39.704173", "session_id": "1c383991-694e-4a98-883d-b44d1f161da3"}	\N
9aeca584-2a3d-4b32-be35-2e41b0052a55	app_user	DELETE	session	8f924bc4-9459-4de3-b216-1eea352b79f2	2026-11-01 16:28:36.550398	SUCCESS	{"user_id": "b41177e3-3544-41fe-b248-e7d23e35ec74", "expired_at": "2026-10-29T17:13:39.763293", "request_at": "2026-10-28T17:13:39.763411", "session_id": "8f924bc4-9459-4de3-b216-1eea352b79f2"}	\N
c4e18c00-ca0d-47d8-bc59-c2effdfb7854	app_user	DELETE	session	3d253956-8d39-4f81-8f3c-729f84a41f7c	2026-11-01 16:28:36.550398	SUCCESS	{"user_id": "d5bb8505-fc42-4b47-9cf4-23a61d5544ea", "expired_at": "2026-10-29T18:17:32.227226", "request_at": "2026-10-28T18:17:32.227966", "session_id": "3d253956-8d39-4f81-8f3c-729f84a41f7c"}	\N
50271c72-3942-4359-8e4c-cbd360fc5a8e	app_user	DELETE	session	aabd2e83-b5d4-40f0-8b1d-ecc566a1b4c8	2026-11-01 16:28:36.550398	SUCCESS	{"user_id": "d5bb8505-fc42-4b47-9cf4-23a61d5544ea", "expired_at": "2026-10-29T18:17:55.842111", "request_at": "2026-10-28T18:17:55.845035", "session_id": "aabd2e83-b5d4-40f0-8b1d-ecc566a1b4c8"}	\N
7415eecb-cf55-452e-abb6-f06bc2fb5955	app_user	DELETE	session	abe126f8-f9f7-4d3a-9e61-14abf523b81b	2026-11-01 16:28:36.550398	SUCCESS	{"user_id": "9dcf93bb-ae55-476f-933b-959b310433b9", "expired_at": "2026-10-29T18:18:59.956516", "request_at": "2026-10-28T18:18:59.956684", "session_id": "abe126f8-f9f7-4d3a-9e61-14abf523b81b"}	\N
f93c62c1-aac1-45a6-adc6-da4900c7ede2	app_user	DELETE	session	c50563d1-6eed-4366-81a0-93ec5556f322	2026-11-01 16:28:36.550398	SUCCESS	{"user_id": "d5bb8505-fc42-4b47-9cf4-23a61d5544ea", "expired_at": "2026-10-29T18:33:29.688183", "request_at": "2026-10-28T18:33:29.688669", "session_id": "c50563d1-6eed-4366-81a0-93ec5556f322"}	\N
61d6cd5e-017a-4a13-8d70-a409dae07a99	app_user	DELETE	session	7bb28cf9-d420-452c-b48e-3678a9270cdc	2026-11-01 16:28:36.550398	SUCCESS	{"user_id": "575742ff-0b77-48f3-96e1-999fed4f126e", "expired_at": "2026-10-29T18:40:14.487646", "request_at": "2026-10-28T18:40:14.487709", "session_id": "7bb28cf9-d420-452c-b48e-3678a9270cdc"}	\N
f78fd58b-e703-4e72-b24b-4ad0778ae630	app_user	DELETE	session	3b50c495-3cbb-41ad-8cbb-bfa1b06ff754	2026-11-01 16:28:36.550398	SUCCESS	{"user_id": "575742ff-0b77-48f3-96e1-999fed4f126e", "expired_at": "2026-10-29T18:40:46.548364", "request_at": "2026-10-28T18:40:46.548455", "session_id": "3b50c495-3cbb-41ad-8cbb-bfa1b06ff754"}	\N
6142719a-5cd8-4171-bf52-d61ce8b40ef8	app_user	DELETE	session	9cd7b688-3235-4a74-82ec-91841201aac9	2026-11-01 16:28:36.550398	SUCCESS	{"user_id": "e6e4a4c3-099e-4048-a0f1-516991ef9f02", "expired_at": "2026-10-30T14:04:14.37757", "request_at": "2026-10-29T14:04:14.377876", "session_id": "9cd7b688-3235-4a74-82ec-91841201aac9"}	\N
40390f4e-30ca-4d82-818f-d8fe8fca5d7e	app_user	DELETE	session	dbef8399-8227-4f73-9201-63e018c21920	2026-11-01 16:28:36.550398	SUCCESS	{"user_id": "3445eae9-707b-46c8-87bb-73adfc867172", "expired_at": "2026-11-02T15:45:28.375085", "request_at": "2026-11-01T15:45:28.375132", "session_id": "dbef8399-8227-4f73-9201-63e018c21920"}	\N
6f7e59ef-3b2d-4799-8b2b-bfaf9ba8b512	app_user	DELETE	session	5efa557b-bddb-4826-aba2-9f98d83eee69	2026-11-01 16:28:36.550398	SUCCESS	{"user_id": "3445eae9-707b-46c8-87bb-73adfc867172", "expired_at": "2026-11-02T15:45:57.965383", "request_at": "2026-11-01T15:45:57.965492", "session_id": "5efa557b-bddb-4826-aba2-9f98d83eee69"}	\N
0acadb8f-5095-454d-90e2-486300ae6f1b	app_user	DELETE	session	ff03c564-a43c-44b3-a733-a1ff535ffe21	2026-11-01 16:28:36.550398	SUCCESS	{"user_id": "3445eae9-707b-46c8-87bb-73adfc867172", "expired_at": "2026-11-02T15:55:15.083855", "request_at": "2026-11-01T15:55:15.083928", "session_id": "ff03c564-a43c-44b3-a733-a1ff535ffe21"}	\N
ff85bdec-c498-493b-a71c-15409d10362e	app_user	DELETE	session	1d0a18c9-d0e5-4b65-9f2a-73cdaa7c1d9d	2026-11-01 16:28:36.550398	SUCCESS	{"user_id": "ace5a7c2-6ecf-46bc-be8f-dcb81fcd1973", "expired_at": "2026-11-02T16:06:24.630969", "request_at": "2026-11-01T16:06:24.631", "session_id": "1d0a18c9-d0e5-4b65-9f2a-73cdaa7c1d9d"}	\N
c302fdb0-d3e5-48b3-b097-52c152f68f76	app_user	DELETE	user	b41177e3-3544-41fe-b248-e7d23e35ec74	2026-11-01 16:28:36.550398	SUCCESS	{"name": "Rizky", "role": "tunanetra", "email": "user1@gmail.com", "user_id": "b41177e3-3544-41fe-b248-e7d23e35ec74", "provider_id": null, "auth_provider": "email"}	\N
33f44ca3-381c-43a4-860a-b01cdd00f3d1	app_user	DELETE	user	2bc00837-83e9-40b1-bd97-c3ae4f217012	2026-11-01 16:28:36.550398	SUCCESS	{"name": "Pengguna Tunanetra", "role": "tunanetra", "email": "tunanetra@example.com", "user_id": "2bc00837-83e9-40b1-bd97-c3ae4f217012", "provider_id": null, "auth_provider": "email"}	\N
eeb9ff5c-2a69-4172-b469-26c777ddb746	app_user	DELETE	user	69fe7760-540b-4280-a245-c24ff4e1eaff	2026-11-01 16:28:36.550398	SUCCESS	{"name": "Pengguna Pendamping", "role": "pendamping", "email": "pendamping@example.com", "user_id": "69fe7760-540b-4280-a245-c24ff4e1eaff", "provider_id": null, "auth_provider": "email"}	\N
e24fbc4d-bdc1-420e-9888-47631d5df91c	app_user	DELETE	user	d5bb8505-fc42-4b47-9cf4-23a61d5544ea	2026-11-01 16:28:36.550398	SUCCESS	{"name": "user", "role": "pendamping", "email": "user11@gmail.com", "user_id": "d5bb8505-fc42-4b47-9cf4-23a61d5544ea", "provider_id": null, "auth_provider": "email"}	\N
5c9990a5-ad9a-4f21-86ab-f5366ffb0b94	app_user	DELETE	user	9dcf93bb-ae55-476f-933b-959b310433b9	2026-11-01 16:28:36.550398	SUCCESS	{"name": "user", "role": "pendamping", "email": "user12@gmail.com", "user_id": "9dcf93bb-ae55-476f-933b-959b310433b9", "provider_id": null, "auth_provider": "email"}	\N
bf0dd6ae-caea-45b3-82a4-53e9595bc035	app_user	DELETE	user	575742ff-0b77-48f3-96e1-999fed4f126e	2026-11-01 16:28:36.550398	SUCCESS	{"name": "user3", "role": "pendamping", "email": "user3@gmail.com", "user_id": "575742ff-0b77-48f3-96e1-999fed4f126e", "provider_id": null, "auth_provider": "email"}	\N
d33d7938-2660-49e3-adf4-db500936b680	app_user	DELETE	user	e6e4a4c3-099e-4048-a0f1-516991ef9f02	2026-11-01 16:28:36.550398	SUCCESS	{"name": "user44", "role": "pendamping", "email": "user44@gmail.com", "user_id": "e6e4a4c3-099e-4048-a0f1-516991ef9f02", "provider_id": null, "auth_provider": "email"}	\N
ce6c84a9-05b0-4c92-a1cb-d22a0c1adcb1	app_user	DELETE	user	3445eae9-707b-46c8-87bb-73adfc867172	2026-11-01 16:28:36.550398	SUCCESS	{"name": "user12", "role": "pendamping", "email": "user123@gmail.com", "user_id": "3445eae9-707b-46c8-87bb-73adfc867172", "provider_id": null, "auth_provider": "email"}	\N
f526151a-e508-49bc-8e3d-b2e2e9089ffd	app_user	DELETE	user	ace5a7c2-6ecf-46bc-be8f-dcb81fcd1973	2026-11-01 16:28:36.550398	SUCCESS	{"name": "firgi", "role": "pendamping", "email": "firgi@gmail.com", "user_id": "ace5a7c2-6ecf-46bc-be8f-dcb81fcd1973", "provider_id": null, "auth_provider": "email"}	\N
7bcf672a-e11f-4c21-9682-93c6626a7a93	anonymous	INSERT	user	64afbdae-d3a1-41cd-be7a-26c2205581ea	2026-11-01 16:31:13.841186	SUCCESS	\N	{"name": "user1", "role": "pendamping", "email": "user1@gmail.com", "user_id": "64afbdae-d3a1-41cd-be7a-26c2205581ea", "provider_id": null, "auth_provider": "email"}
b8778315-dbf0-4a27-bc2f-d88385843b86	64afbdae-d3a1-41cd-be7a-26c2205581ea	INSERT	session	ebefed61-8d22-45cf-9549-4c5a1a36dbe2	2026-11-01 16:31:13.853958	SUCCESS	\N	{"user_id": "64afbdae-d3a1-41cd-be7a-26c2205581ea", "expired_at": "2026-11-02T16:31:13.853936", "request_at": "2026-11-01T16:31:13.853958", "session_id": "ebefed61-8d22-45cf-9549-4c5a1a36dbe2"}
18c511b6-38bd-4dd4-a033-a6547eb3bab6	anonymous	INSERT	user	df7f4aa4-357f-46c4-bdb2-29340266d8ce	2026-11-01 16:34:44.189922	SUCCESS	\N	{"name": "Uji Cipher", "role": "pendamping", "email": "uji.cipher.1793525684@example.com", "user_id": "df7f4aa4-357f-46c4-bdb2-29340266d8ce", "provider_id": null, "auth_provider": "email"}
3725dc2a-b94c-4be4-ba5e-1fa7ad04b654	df7f4aa4-357f-46c4-bdb2-29340266d8ce	INSERT	session	97edc36f-8162-43b5-8608-2d875b3bf5a7	2026-11-01 16:34:44.20563	SUCCESS	\N	{"user_id": "df7f4aa4-357f-46c4-bdb2-29340266d8ce", "expired_at": "2026-11-02T16:34:44.205602", "request_at": "2026-11-01T16:34:44.20563", "session_id": "97edc36f-8162-43b5-8608-2d875b3bf5a7"}
8dfc6287-2545-4118-9d70-e2f3cdad8ebc	app_user	DELETE	user	df7f4aa4-357f-46c4-bdb2-29340266d8ce	2026-11-01 16:34:44.303246	SUCCESS	{"name": "Uji Cipher", "role": "pendamping", "email": "uji.cipher.1793525684@example.com", "user_id": "df7f4aa4-357f-46c4-bdb2-29340266d8ce", "provider_id": null, "auth_provider": "email"}	\N
5423bb74-0adb-4977-a27e-1f60425fb9db	postgres	DELETE	session	97edc36f-8162-43b5-8608-2d875b3bf5a7	2026-11-01 16:34:44.303246	SUCCESS	{"user_id": "df7f4aa4-357f-46c4-bdb2-29340266d8ce", "expired_at": "2026-11-02T16:34:44.205602", "request_at": "2026-11-01T16:34:44.20563", "session_id": "97edc36f-8162-43b5-8608-2d875b3bf5a7"}	\N
b4897e46-30eb-4f9f-ab89-a84068f95da1	anonymous	INSERT	user	ae5e10ca-252d-4d7f-8366-9f7736de3c2d	2026-11-01 16:37:02.88341	SUCCESS	\N	{"name": "user2", "role": "pendamping", "email": "user2@gmail.com", "user_id": "ae5e10ca-252d-4d7f-8366-9f7736de3c2d", "provider_id": null, "auth_provider": "email"}
f7186bee-0461-4e2c-9277-a4d600ddb926	ae5e10ca-252d-4d7f-8366-9f7736de3c2d	INSERT	session	b74dd149-366a-43bb-bb89-933949617261	2026-11-01 16:37:02.89081	SUCCESS	\N	{"user_id": "ae5e10ca-252d-4d7f-8366-9f7736de3c2d", "expired_at": "2026-11-02T16:37:02.890779", "request_at": "2026-11-01T16:37:02.89081", "session_id": "b74dd149-366a-43bb-bb89-933949617261"}
73346148-f776-4f17-83c3-324287559803	anonymous	INSERT	user	425b6201-3b57-464f-bb6b-f1ad528211b8	2026-11-01 18:15:27.597593	SUCCESS	\N	{"name": "tes", "role": "pendamping", "email": "tes@gmail.com", "user_id": "425b6201-3b57-464f-bb6b-f1ad528211b8", "provider_id": null, "auth_provider": "email"}
97da443b-9181-40c7-9511-2f0073685c16	425b6201-3b57-464f-bb6b-f1ad528211b8	INSERT	session	9edb6d74-ae2f-488c-8798-820e428b4c8b	2026-11-01 18:15:27.618798	SUCCESS	\N	{"user_id": "425b6201-3b57-464f-bb6b-f1ad528211b8", "expired_at": "2026-11-02T18:15:27.618752", "request_at": "2026-11-01T18:15:27.618798", "session_id": "9edb6d74-ae2f-488c-8798-820e428b4c8b"}
19d2e87f-c923-47ea-8369-7951e9476443	anonymous	INSERT	user	4f2c362c-51ec-4083-bd5a-a98007f31926	2026-11-03 20:58:52.784919	SUCCESS	\N	{"name": "alyana", "role": "pendamping", "email": "alyanamaharani8@gmail.com", "user_id": "4f2c362c-51ec-4083-bd5a-a98007f31926", "provider_id": null, "auth_provider": "email"}
7ae398e5-4088-4dd8-9092-50886151452c	4f2c362c-51ec-4083-bd5a-a98007f31926	INSERT	session	7bf997d8-3a12-43d2-a52e-21d57f20db05	2026-11-03 20:58:53.452947	SUCCESS	\N	{"user_id": "4f2c362c-51ec-4083-bd5a-a98007f31926", "expired_at": "2026-11-04T20:58:53.45279", "request_at": "2026-11-03T20:58:53.452947", "session_id": "7bf997d8-3a12-43d2-a52e-21d57f20db05"}
fd464540-4a39-41b7-9cd3-44506d413c57	postgres	DELETE	user	4f2c362c-51ec-4083-bd5a-a98007f31926	2026-11-03 21:04:30.797107	SUCCESS	{"name": "alyana", "role": "pendamping", "email": "alyanamaharani8@gmail.com", "user_id": "4f2c362c-51ec-4083-bd5a-a98007f31926", "provider_id": null, "auth_provider": "email"}	\N
4c130e28-c5df-49e2-80aa-07434b675045	postgres	DELETE	session	7bf997d8-3a12-43d2-a52e-21d57f20db05	2026-11-03 21:04:30.797107	SUCCESS	{"user_id": "4f2c362c-51ec-4083-bd5a-a98007f31926", "expired_at": "2026-11-04T20:58:53.45279", "request_at": "2026-11-03T20:58:53.452947", "session_id": "7bf997d8-3a12-43d2-a52e-21d57f20db05"}	\N
aa7e9dc8-a4e3-44c6-b788-86b4b53b4ae1	postgres	DELETE	user	425b6201-3b57-464f-bb6b-f1ad528211b8	2026-11-03 21:05:14.484092	SUCCESS	{"name": "tes", "role": "pendamping", "email": "tes@gmail.com", "user_id": "425b6201-3b57-464f-bb6b-f1ad528211b8", "provider_id": null, "auth_provider": "email"}	\N
4aa73b80-9540-4fb5-a90e-a9acb1a41904	postgres	DELETE	session	9edb6d74-ae2f-488c-8798-820e428b4c8b	2026-11-03 21:05:14.484092	SUCCESS	{"user_id": "425b6201-3b57-464f-bb6b-f1ad528211b8", "expired_at": "2026-11-02T18:15:27.618752", "request_at": "2026-11-01T18:15:27.618798", "session_id": "9edb6d74-ae2f-488c-8798-820e428b4c8b"}	\N
0e1c8a0a-ee71-451a-8c84-c9c21f4b66d2	anonymous	INSERT	user	e9a8e412-105a-4cd6-aeef-00fd0b422542	2026-11-03 21:26:06.151361	SUCCESS	\N	{"name": "user3", "role": "pendamping", "email": "user3@gmail.com", "user_id": "e9a8e412-105a-4cd6-aeef-00fd0b422542", "provider_id": null, "auth_provider": "email"}
2ac511c4-7f6b-4f7e-a50b-a03f23ec0ae8	e9a8e412-105a-4cd6-aeef-00fd0b422542	INSERT	session	f54eae8b-094b-48e9-aac0-561702329018	2026-11-03 21:26:06.200888	SUCCESS	\N	{"user_id": "e9a8e412-105a-4cd6-aeef-00fd0b422542", "expired_at": "2026-11-04T21:26:06.200715", "request_at": "2026-11-03T21:26:06.200888", "session_id": "f54eae8b-094b-48e9-aac0-561702329018"}
c89aff3a-1bff-475c-83d3-b850fc71189a	anonymous	INSERT	user	c823522d-9656-4490-98cf-86f25ba6c241	2026-11-03 21:36:13.802749	SUCCESS	\N	{"name": "user4", "role": "pendamping", "email": "user4@gmail.com", "user_id": "c823522d-9656-4490-98cf-86f25ba6c241", "provider_id": null, "auth_provider": "email"}
6da4bb74-0a93-4d20-9516-92833ee3e1f4	c823522d-9656-4490-98cf-86f25ba6c241	INSERT	session	9deb94b7-7e9f-4bad-94d8-d24560fed161	2026-11-03 21:36:13.829465	SUCCESS	\N	{"user_id": "c823522d-9656-4490-98cf-86f25ba6c241", "expired_at": "2026-11-04T21:36:13.828786", "request_at": "2026-11-03T21:36:13.829465", "session_id": "9deb94b7-7e9f-4bad-94d8-d24560fed161"}
bacfb0ba-1ff0-45db-981e-59e74fd5fec8	anonymous	INSERT	user	1d7199f1-9e24-4333-bfd6-6a963c05cff9	2026-11-06 16:28:33.989365	SUCCESS	\N	{"name": "jake", "role": "pendamping", "email": "jake@gmail.com", "user_id": "1d7199f1-9e24-4333-bfd6-6a963c05cff9", "provider_id": null, "auth_provider": "email"}
75ee489e-df26-436b-94f9-10b0f4940a38	1d7199f1-9e24-4333-bfd6-6a963c05cff9	INSERT	session	a20f6287-758a-41ac-a3f0-c2db67fd5eb1	2026-11-06 16:28:34.239207	SUCCESS	\N	{"user_id": "1d7199f1-9e24-4333-bfd6-6a963c05cff9", "expired_at": "2026-11-07T16:28:34.238218", "request_at": "2026-11-06T16:28:34.239207", "session_id": "a20f6287-758a-41ac-a3f0-c2db67fd5eb1"}
f1130231-6a33-49a4-80bb-3e46a2d9fcf6	anonymous	LOGIN	user	jake@gmail.com	2026-11-06 16:28:56.113802	FAILED	\N	\N
992d309f-50e3-4373-b001-a9c701282e0b	1d7199f1-9e24-4333-bfd6-6a963c05cff9	INSERT	session	438ac9dc-846e-4611-83b0-e84434c5f0e0	2026-11-06 16:30:12.693765	SUCCESS	\N	{"user_id": "1d7199f1-9e24-4333-bfd6-6a963c05cff9", "expired_at": "2026-11-07T16:30:12.692918", "request_at": "2026-11-06T16:30:12.693765", "session_id": "438ac9dc-846e-4611-83b0-e84434c5f0e0"}
ff4e7a58-67c9-4163-9a6f-6d8700274a7c	1d7199f1-9e24-4333-bfd6-6a963c05cff9	LOGIN	user	1d7199f1-9e24-4333-bfd6-6a963c05cff9	2026-11-06 16:30:12.697392	SUCCESS	\N	\N
5001358d-ba1d-4810-bc2d-23e4ace076de	1d7199f1-9e24-4333-bfd6-6a963c05cff9	INSERT	session	c82cf0a9-0715-4993-9a94-336d69cdaaab	2026-11-06 16:47:22.071877	SUCCESS	\N	{"user_id": "1d7199f1-9e24-4333-bfd6-6a963c05cff9", "expired_at": "2026-11-07T16:47:22.071213", "request_at": "2026-11-06T16:47:22.071877", "session_id": "c82cf0a9-0715-4993-9a94-336d69cdaaab"}
d41da0b3-6bd8-48eb-8866-5fb59c1410b5	1d7199f1-9e24-4333-bfd6-6a963c05cff9	LOGIN	user	1d7199f1-9e24-4333-bfd6-6a963c05cff9	2026-11-06 16:47:22.086707	SUCCESS	\N	\N
f0f35eb7-141a-437a-9d3f-bb83f032209e	anonymous	INSERT	user	27269538-55f1-491d-b51c-8ad0198d6e2e	2026-11-25 12:26:12.517635	SUCCESS	\N	{"name": "Mirza Nabil", "role": "pendamping", "email": "mrznbl2007@gmail.com", "user_id": "27269538-55f1-491d-b51c-8ad0198d6e2e", "provider_id": "109202886595588036377", "auth_provider": "google"}
f5598f48-1832-4cba-96d4-f1046ef189e6	27269538-55f1-491d-b51c-8ad0198d6e2e	INSERT	session	0477c611-3da9-436f-b1c0-ec15c6e836c5	2026-11-25 12:26:12.740331	SUCCESS	\N	{"user_id": "27269538-55f1-491d-b51c-8ad0198d6e2e", "expired_at": "2026-11-26T12:26:12.739996", "request_at": "2026-11-25T12:26:12.740331", "session_id": "0477c611-3da9-436f-b1c0-ec15c6e836c5"}
f96cf0e3-fa95-4c16-9b6c-e367d40a92c2	27269538-55f1-491d-b51c-8ad0198d6e2e	INSERT	device_token	39dfb9b6-90cc-4943-9808-8e9c7503b285	2026-11-25 12:26:12.911076	SUCCESS	\N	{"user_id": "27269538-55f1-491d-b51c-8ad0198d6e2e", "platform": "android", "token_id": "39dfb9b6-90cc-4943-9808-8e9c7503b285", "upload_at": "2026-11-25T12:26:12.911076"}
8b05c795-4be7-43cd-8421-b26e0d2f9eda	anonymous	INSERT	user	540f34fc-60d2-4db5-bf54-2638ce161c55	2026-11-25 13:08:53.994485	SUCCESS	\N	{"name": "alyana Maharani gustav", "role": "pendamping", "email": "alyanamaharani8@gmail.com", "user_id": "540f34fc-60d2-4db5-bf54-2638ce161c55", "provider_id": "116642116152928825755", "auth_provider": "google"}
71601f12-1fe7-45d7-88a5-3eb0d7d36183	540f34fc-60d2-4db5-bf54-2638ce161c55	INSERT	session	907fab61-e565-4029-84b2-7b82c51205a6	2026-11-25 13:08:54.078315	SUCCESS	\N	{"user_id": "540f34fc-60d2-4db5-bf54-2638ce161c55", "expired_at": "2026-11-26T13:08:54.077876", "request_at": "2026-11-25T13:08:54.078315", "session_id": "907fab61-e565-4029-84b2-7b82c51205a6"}
23ff1f5a-06ba-4b0e-9bf1-8a694178af83	540f34fc-60d2-4db5-bf54-2638ce161c55	INSERT	device_token	057f16a7-5b56-4882-a9ad-0fc67c3808e3	2026-11-25 13:08:54.265026	SUCCESS	\N	{"user_id": "540f34fc-60d2-4db5-bf54-2638ce161c55", "platform": "android", "token_id": "057f16a7-5b56-4882-a9ad-0fc67c3808e3", "upload_at": "2026-11-25T13:08:54.265026"}
1d4bbff4-edc5-481b-a833-daff5f961e94	app_user	DELETE	device_token	057f16a7-5b56-4882-a9ad-0fc67c3808e3	2026-11-25 13:10:04.630702	SUCCESS	{"user_id": "540f34fc-60d2-4db5-bf54-2638ce161c55", "platform": "android", "token_id": "057f16a7-5b56-4882-a9ad-0fc67c3808e3", "upload_at": "2026-11-25T13:08:54.265026"}	\N
c07d2163-ddbe-4ebc-b752-f6ae1e26ccd1	app_user	DELETE	session	907fab61-e565-4029-84b2-7b82c51205a6	2026-11-25 13:10:04.659148	SUCCESS	{"user_id": "540f34fc-60d2-4db5-bf54-2638ce161c55", "expired_at": "2026-11-26T13:08:54.077876", "request_at": "2026-11-25T13:08:54.078315", "session_id": "907fab61-e565-4029-84b2-7b82c51205a6"}	\N
8d44eee1-761a-4241-8d01-0cbbd3c9bc0b	anonymous	INSERT	user	35aeb6f6-57fa-42e7-902f-f081d6f43acf	2026-11-25 13:10:25.223356	SUCCESS	\N	{"name": "Alyana Maharani", "role": "tunanetra", "email": "alyanamaharani1@gmail.com", "user_id": "35aeb6f6-57fa-42e7-902f-f081d6f43acf", "provider_id": "109824962814295792435", "auth_provider": "google"}
8edaca07-db62-4d41-97b3-98f027c30a5e	35aeb6f6-57fa-42e7-902f-f081d6f43acf	INSERT	session	155a8bf4-74cb-4400-a967-457a6b3d13fc	2026-11-25 13:10:25.24277	SUCCESS	\N	{"user_id": "35aeb6f6-57fa-42e7-902f-f081d6f43acf", "expired_at": "2026-11-26T13:10:25.242656", "request_at": "2026-11-25T13:10:25.24277", "session_id": "155a8bf4-74cb-4400-a967-457a6b3d13fc"}
4740b6ba-e5e9-4922-92fa-6cc0452629d8	35aeb6f6-57fa-42e7-902f-f081d6f43acf	INSERT	device_token	1559f5e5-69c0-4c72-8972-a61c853526b7	2026-11-25 13:10:25.32312	SUCCESS	\N	{"user_id": "35aeb6f6-57fa-42e7-902f-f081d6f43acf", "platform": "android", "token_id": "1559f5e5-69c0-4c72-8972-a61c853526b7", "upload_at": "2026-11-25T13:10:25.32312"}
fd1c9493-16c4-4c2b-bd30-876f94241636	app_user	DELETE	device_token	1559f5e5-69c0-4c72-8972-a61c853526b7	2026-11-25 13:13:35.28788	SUCCESS	{"user_id": "35aeb6f6-57fa-42e7-902f-f081d6f43acf", "platform": "android", "token_id": "1559f5e5-69c0-4c72-8972-a61c853526b7", "upload_at": "2026-11-25T13:10:25.32312"}	\N
183cda37-cfe2-4114-bb7b-61654f1354b8	app_user	DELETE	session	155a8bf4-74cb-4400-a967-457a6b3d13fc	2026-11-25 13:13:35.410406	SUCCESS	{"user_id": "35aeb6f6-57fa-42e7-902f-f081d6f43acf", "expired_at": "2026-11-26T13:10:25.242656", "request_at": "2026-11-25T13:10:25.24277", "session_id": "155a8bf4-74cb-4400-a967-457a6b3d13fc"}	\N
ffe17113-6c95-49b3-9e7e-8cee74b9f722	540f34fc-60d2-4db5-bf54-2638ce161c55	INSERT	session	179ece89-f31f-4e5e-9ce4-09773ef44e74	2026-11-25 13:13:43.157832	SUCCESS	\N	{"user_id": "540f34fc-60d2-4db5-bf54-2638ce161c55", "expired_at": "2026-11-26T13:13:43.156977", "request_at": "2026-11-25T13:13:43.157832", "session_id": "179ece89-f31f-4e5e-9ce4-09773ef44e74"}
5c86e263-5255-4bd0-978f-3fc3e592c10f	540f34fc-60d2-4db5-bf54-2638ce161c55	INSERT	device_token	9dc7e26e-37b5-40d6-a88f-f8fe459d848c	2026-11-25 13:13:43.200946	SUCCESS	\N	{"user_id": "540f34fc-60d2-4db5-bf54-2638ce161c55", "platform": "android", "token_id": "9dc7e26e-37b5-40d6-a88f-f8fe459d848c", "upload_at": "2026-11-25T13:13:43.200946"}
d7b954d7-7108-469a-898b-ad48a97e45e6	35aeb6f6-57fa-42e7-902f-f081d6f43acf	INSERT	session	55fc86e8-c240-43c4-b593-478882c22b99	2026-11-25 13:14:36.040691	SUCCESS	\N	{"user_id": "35aeb6f6-57fa-42e7-902f-f081d6f43acf", "expired_at": "2026-11-26T13:14:36.040599", "request_at": "2026-11-25T13:14:36.040691", "session_id": "55fc86e8-c240-43c4-b593-478882c22b99"}
b1e1f8fe-bf59-400e-8037-62762ee4de45	540f34fc-60d2-4db5-bf54-2638ce161c55	INSERT	request	52633a97-2e41-4c56-98c1-8c401f2b78e3	2026-11-25 13:13:52.549077	SUCCESS	\N	{"status": "Menunggu", "request_at": "2026-11-25T13:13:52.549077", "request_id": "52633a97-2e41-4c56-98c1-8c401f2b78e3", "companion_id": "540f34fc-60d2-4db5-bf54-2638ce161c55", "responded_at": null, "visually_impaired_id": "35aeb6f6-57fa-42e7-902f-f081d6f43acf"}
eabd9f5f-3ac9-4f69-a09b-e53cfd570064	app_user	DELETE	device_token	9dc7e26e-37b5-40d6-a88f-f8fe459d848c	2026-11-25 13:14:31.44482	SUCCESS	{"user_id": "540f34fc-60d2-4db5-bf54-2638ce161c55", "platform": "android", "token_id": "9dc7e26e-37b5-40d6-a88f-f8fe459d848c", "upload_at": "2026-11-25T13:13:43.200946"}	\N
b616124a-a77b-4e22-9bc4-b1705658eeae	app_user	DELETE	session	179ece89-f31f-4e5e-9ce4-09773ef44e74	2026-11-25 13:14:31.45975	SUCCESS	{"user_id": "540f34fc-60d2-4db5-bf54-2638ce161c55", "expired_at": "2026-11-26T13:13:43.156977", "request_at": "2026-11-25T13:13:43.157832", "session_id": "179ece89-f31f-4e5e-9ce4-09773ef44e74"}	\N
379468d7-acaf-4798-9ad4-a115016d7c93	35aeb6f6-57fa-42e7-902f-f081d6f43acf	UPDATE	request	52633a97-2e41-4c56-98c1-8c401f2b78e3	2026-11-25 13:14:46.481205	SUCCESS	{"status": "Menunggu", "request_at": "2026-11-25T13:13:52.549077", "request_id": "52633a97-2e41-4c56-98c1-8c401f2b78e3", "companion_id": "540f34fc-60d2-4db5-bf54-2638ce161c55", "responded_at": null, "visually_impaired_id": "35aeb6f6-57fa-42e7-902f-f081d6f43acf"}	{"status": "Terhubung", "request_at": "2026-11-25T13:13:52.549077", "request_id": "52633a97-2e41-4c56-98c1-8c401f2b78e3", "companion_id": "540f34fc-60d2-4db5-bf54-2638ce161c55", "responded_at": "2026-11-25T13:14:46.481205", "visually_impaired_id": "35aeb6f6-57fa-42e7-902f-f081d6f43acf"}
0d18043f-4be4-446a-9a6f-9aa7f6c30f61	540f34fc-60d2-4db5-bf54-2638ce161c55	INSERT	request	eec580c7-7298-47a2-863e-1b075f518dd9	2026-11-25 13:20:03.872158	SUCCESS	\N	{"status": "Menunggu", "request_at": "2026-11-25T13:20:03.872158", "request_id": "eec580c7-7298-47a2-863e-1b075f518dd9", "companion_id": "540f34fc-60d2-4db5-bf54-2638ce161c55", "responded_at": null, "visually_impaired_id": "35aeb6f6-57fa-42e7-902f-f081d6f43acf"}
52616aea-7a53-47ce-a186-46932de5f0c3	35aeb6f6-57fa-42e7-902f-f081d6f43acf	INSERT	device_token	6bae6625-fcfe-40a4-abf5-5f7d2dea5f14	2026-11-25 13:14:36.065877	SUCCESS	\N	{"user_id": "35aeb6f6-57fa-42e7-902f-f081d6f43acf", "platform": "android", "token_id": "6bae6625-fcfe-40a4-abf5-5f7d2dea5f14", "upload_at": "2026-11-25T13:14:36.065877"}
2c77f2c4-45b5-4206-afdb-24702ddecbc4	app_user	DELETE	device_token	6bae6625-fcfe-40a4-abf5-5f7d2dea5f14	2026-11-25 13:18:52.304783	SUCCESS	{"user_id": "35aeb6f6-57fa-42e7-902f-f081d6f43acf", "platform": "android", "token_id": "6bae6625-fcfe-40a4-abf5-5f7d2dea5f14", "upload_at": "2026-11-25T13:14:36.065877"}	\N
f870d1df-cb57-463b-bd57-d86f64773ad3	app_user	DELETE	session	55fc86e8-c240-43c4-b593-478882c22b99	2026-11-25 13:18:52.479082	SUCCESS	{"user_id": "35aeb6f6-57fa-42e7-902f-f081d6f43acf", "expired_at": "2026-11-26T13:14:36.040599", "request_at": "2026-11-25T13:14:36.040691", "session_id": "55fc86e8-c240-43c4-b593-478882c22b99"}	\N
ee9f843f-140e-4fe1-bf65-6c163927f5d0	540f34fc-60d2-4db5-bf54-2638ce161c55	INSERT	session	cd8b0b53-20c0-413e-b3ee-314334184230	2026-11-25 13:19:16.709968	SUCCESS	\N	{"user_id": "540f34fc-60d2-4db5-bf54-2638ce161c55", "expired_at": "2026-11-26T13:19:16.709417", "request_at": "2026-11-25T13:19:16.709968", "session_id": "cd8b0b53-20c0-413e-b3ee-314334184230"}
8e33ff47-b9fd-44ab-b251-83baf1751362	540f34fc-60d2-4db5-bf54-2638ce161c55	INSERT	device_token	f06e5ee1-6c7c-4dc2-b849-6b9749d0cdcd	2026-11-25 13:19:16.756096	SUCCESS	\N	{"user_id": "540f34fc-60d2-4db5-bf54-2638ce161c55", "platform": "android", "token_id": "f06e5ee1-6c7c-4dc2-b849-6b9749d0cdcd", "upload_at": "2026-11-25T13:19:16.756096"}
4dcf6828-fc07-4cb7-8445-64b17401242b	540f34fc-60d2-4db5-bf54-2638ce161c55	DELETE	request	52633a97-2e41-4c56-98c1-8c401f2b78e3	2026-11-25 13:19:41.467931	SUCCESS	{"status": "Terhubung", "request_at": "2026-11-25T13:13:52.549077", "request_id": "52633a97-2e41-4c56-98c1-8c401f2b78e3", "companion_id": "540f34fc-60d2-4db5-bf54-2638ce161c55", "responded_at": "2026-11-25T13:14:46.481205", "visually_impaired_id": "35aeb6f6-57fa-42e7-902f-f081d6f43acf"}	\N
\.


--
-- Data for Name: companion; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.companion (user_id, address, phone_number) FROM stdin;
64afbdae-d3a1-41cd-be7a-26c2205581ea	v1:vKfvAsR+VC8f6E1i2hpESQTEMoDEv0O40mgFTsPKLkZc	v1:EWHVnllG+56TPeowY/yZ9lTYAC56yCfyGw6X0lUaXpG1pvlZtec=
ae5e10ca-252d-4d7f-8366-9f7736de3c2d	v1:eh9xwp6eZKZgNHSuybdVwcosXZCjDiLsMPom9MHrZ2cX8ao=	v1:zBT3bKnAJQ7zl0rZi1XR7nsC/9m9v8i7I2/C6mcXeXtadh4gGA==
e9a8e412-105a-4cd6-aeef-00fd0b422542	v1:LghXnhUngMV7wrzpOd5DR0pIdDPga7R2/32nFESlmg==	v1:2KtlztBzBQq9cwMYi8uDC+rUuo1x8dltbsTE7HW9YQGpAM8Oq71Y
c823522d-9656-4490-98cf-86f25ba6c241	v1:Gqal6/EO8gT3Q7D6uxsrwds4odZVZlP041BOKwSfoA==	v1:2S40qhj2wmTXf6Hdh47IdPQaUGDA0cuhoRz1pDfIsuyyX7TbOxY=
1d7199f1-9e24-4333-bfd6-6a963c05cff9	v1:buU0nBef0qlP3kd4M0zFcUkBazk6yfBfp44+pMxd26vE4Q==	v1:Ob3da5sdzqJsr0+emH8D+jVIBycPQBdTx1M7tH+PGxtY+e95hCya7A==
27269538-55f1-491d-b51c-8ad0198d6e2e	\N	\N
540f34fc-60d2-4db5-bf54-2638ce161c55	\N	\N
\.


--
-- Data for Name: device_token; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.device_token (token_id, user_id, token, platform, upload_at) FROM stdin;
39dfb9b6-90cc-4943-9808-8e9c7503b285	27269538-55f1-491d-b51c-8ad0198d6e2e	fkskf3VzQOiMnB-7itdkwW:APA91bE55ONqR0OhxPwTOoTyqbWYM6ulOg1tviY-Zta8JOSDqin7Uzm-d1q5Es5AbMBmEAavaJF1Bj9W6mQLMvPj-_TdkT6l_WKVELXtEBGvX195V7R7Q_8	android	2026-11-25 12:26:12.911076
f06e5ee1-6c7c-4dc2-b849-6b9749d0cdcd	540f34fc-60d2-4db5-bf54-2638ce161c55	dGeKBSSLQSOk7N99j0Y2xn:APA91bFwmj_6nlaYWdN68F8N1jWMREtLgia4zx3lPDILB7UabarKgC_7aXahUQWrSQqyMjhnXjEvCg0-pGFtp_GFPCVOKxi-FBB3_KAlMf0keRDCzDMjr-E	android	2026-11-25 13:19:16.756096
\.


--
-- Data for Name: request; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.request (request_id, visually_impaired_id, companion_id, status, request_at, responded_at) FROM stdin;
eec580c7-7298-47a2-863e-1b075f518dd9	35aeb6f6-57fa-42e7-902f-f081d6f43acf	540f34fc-60d2-4db5-bf54-2638ce161c55	Menunggu	2026-11-25 13:20:03.872158	\N
\.


--
-- Data for Name: schedule; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.schedule (schedule_id, visually_impaired_id, title, repeat_type, "time", day) FROM stdin;
\.


--
-- Data for Name: schedule_request; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.schedule_request (schedule_request_id, visually_impaired_id, companion_id, schedule_id, action, submission_status, title, repeat_type, "time", day) FROM stdin;
\.


--
-- Data for Name: session; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.session (session_id, user_id, session_token, request_at, expired_at) FROM stdin;
ebefed61-8d22-45cf-9549-4c5a1a36dbe2	64afbdae-d3a1-41cd-be7a-26c2205581ea	38ce9a0f997eaefff0b1c8234c6cdf9ac3b7864e4bb87e4c4a85e1e3b3b25669	2026-11-01 16:31:13.853958	2026-11-02 16:31:13.853936
b74dd149-366a-43bb-bb89-933949617261	ae5e10ca-252d-4d7f-8366-9f7736de3c2d	a945923cf06e2b9a885a976c347581d721169e663329b05e6778d9e6bebb2246	2026-11-01 16:37:02.89081	2026-11-02 16:37:02.890779
f54eae8b-094b-48e9-aac0-561702329018	e9a8e412-105a-4cd6-aeef-00fd0b422542	a4810bf0a29575481154a31f59a5b6d4638daea9893a499fde828f7975c125e0	2026-11-03 21:26:06.200888	2026-11-04 21:26:06.200715
9deb94b7-7e9f-4bad-94d8-d24560fed161	c823522d-9656-4490-98cf-86f25ba6c241	23f054ea80d0ffe5d631f9063f465a4065b710d7c782bdc44f1fe2fd0454a778	2026-11-03 21:36:13.829465	2026-11-04 21:36:13.828786
a20f6287-758a-41ac-a3f0-c2db67fd5eb1	1d7199f1-9e24-4333-bfd6-6a963c05cff9	70863975f9b77a65d1891a1f7ecb32e9fec4b9911aa7e9c0449efa13079770df	2026-11-06 16:28:34.239207	2026-11-07 16:28:34.238218
438ac9dc-846e-4611-83b0-e84434c5f0e0	1d7199f1-9e24-4333-bfd6-6a963c05cff9	5df1527aa4dae177e53f45c0f39da3d19a8f93ed0597a0f7d6278393bedeec0f	2026-11-06 16:30:12.693765	2026-11-07 16:30:12.692918
c82cf0a9-0715-4993-9a94-336d69cdaaab	1d7199f1-9e24-4333-bfd6-6a963c05cff9	770e8cc5f6b0653ad629280a2eeeb880c7f9e69ea3c2026a23a1772e9840f302	2026-11-06 16:47:22.071877	2026-11-07 16:47:22.071213
0477c611-3da9-436f-b1c0-ec15c6e836c5	27269538-55f1-491d-b51c-8ad0198d6e2e	751fb0af244e9afde47d99fe1876541200164a89780a4c8880581f0dd85fab7d	2026-11-25 12:26:12.740331	2026-11-26 12:26:12.739996
cd8b0b53-20c0-413e-b3ee-314334184230	540f34fc-60d2-4db5-bf54-2638ce161c55	8dadebcb4d1b4376d400094adfb0651884d449c7f94739b1947a99df28b7898d	2026-11-25 13:19:16.709968	2026-11-26 13:19:16.709417
\.


--
-- Data for Name: user; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public."user" (user_id, role, email, password, auth_provider, name, provider_id) FROM stdin;
64afbdae-d3a1-41cd-be7a-26c2205581ea	pendamping	user1@gmail.com	$2a$10$WIlGGZJEuj.2ejlDMRzwceOTFUvGYHpfcKy.DSngdHYQxek2/uVw.	email	user1	\N
ae5e10ca-252d-4d7f-8366-9f7736de3c2d	pendamping	user2@gmail.com	$2a$10$yUHnUxXfPiQHGDXFK9n/OuzguP8WbRyksltLjD6zEsF9hVI.1oVPq	email	user2	\N
e9a8e412-105a-4cd6-aeef-00fd0b422542	pendamping	user3@gmail.com	$2a$10$lV96dAUVFsRv8YBKmEsDA.16L/7R7.oazqVg4rOsHoWEi3Cw7LiIK	email	user3	\N
c823522d-9656-4490-98cf-86f25ba6c241	pendamping	user4@gmail.com	$2a$10$.fPipyrgqDLESEALjaf/RuIZb6Ppgg18ndHIe/pkD0O2AUx2qWqRe	email	user4	\N
1d7199f1-9e24-4333-bfd6-6a963c05cff9	pendamping	jake@gmail.com	$2a$10$7W8YXVtqnBbq5Pte.qJOj.QZrggaJB4BMiCZsBd9t6MroTSVJ.1sq	email	jake	\N
27269538-55f1-491d-b51c-8ad0198d6e2e	pendamping	mrznbl2007@gmail.com	\N	google	Mirza Nabil	109202886595588036377
540f34fc-60d2-4db5-bf54-2638ce161c55	pendamping	alyanamaharani8@gmail.com	\N	google	alyana Maharani gustav	116642116152928825755
35aeb6f6-57fa-42e7-902f-f081d6f43acf	tunanetra	alyanamaharani1@gmail.com	\N	google	Alyana Maharani	109824962814295792435
\.


--
-- Data for Name: visually_impaired; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.visually_impaired (user_id, latitude, longitude, battery_level, last_seen_at) FROM stdin;
35aeb6f6-57fa-42e7-902f-f081d6f43acf	\N	\N	\N	\N
\.


--
-- Name: audit_logs audit_logs_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.audit_logs
    ADD CONSTRAINT audit_logs_pkey PRIMARY KEY (log_id);


--
-- Name: companion companion_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.companion
    ADD CONSTRAINT companion_pkey PRIMARY KEY (user_id);


--
-- Name: device_token device_token_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.device_token
    ADD CONSTRAINT device_token_pkey PRIMARY KEY (token_id);


--
-- Name: request request_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.request
    ADD CONSTRAINT request_pkey PRIMARY KEY (request_id);


--
-- Name: request request_visually_impaired_id_companion_id_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.request
    ADD CONSTRAINT request_visually_impaired_id_companion_id_key UNIQUE (visually_impaired_id, companion_id);


--
-- Name: schedule schedule_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.schedule
    ADD CONSTRAINT schedule_pkey PRIMARY KEY (schedule_id);


--
-- Name: schedule_request schedule_request_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.schedule_request
    ADD CONSTRAINT schedule_request_pkey PRIMARY KEY (schedule_request_id);


--
-- Name: session session_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.session
    ADD CONSTRAINT session_pkey PRIMARY KEY (session_id);


--
-- Name: session session_session_token_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.session
    ADD CONSTRAINT session_session_token_key UNIQUE (session_token);


--
-- Name: user user_email_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public."user"
    ADD CONSTRAINT user_email_key UNIQUE (email);


--
-- Name: user user_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public."user"
    ADD CONSTRAINT user_pkey PRIMARY KEY (user_id);


--
-- Name: visually_impaired visually_impaired_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.visually_impaired
    ADD CONSTRAINT visually_impaired_pkey PRIMARY KEY (user_id);


--
-- Name: idx_device_token_user; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_device_token_user ON public.device_token USING btree (user_id);


--
-- Name: idx_request_companion; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_request_companion ON public.request USING btree (companion_id);


--
-- Name: idx_request_vi; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_request_vi ON public.request USING btree (visually_impaired_id);


--
-- Name: idx_schedule_req_comp; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_schedule_req_comp ON public.schedule_request USING btree (companion_id);


--
-- Name: idx_schedule_req_vi; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_schedule_req_vi ON public.schedule_request USING btree (visually_impaired_id);


--
-- Name: idx_schedule_vi; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_schedule_vi ON public.schedule USING btree (visually_impaired_id);


--
-- Name: idx_session_user; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_session_user ON public.session USING btree (user_id);


--
-- Name: device_token trg_audit_device_token; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_audit_device_token AFTER INSERT OR DELETE OR UPDATE ON public.device_token FOR EACH ROW EXECUTE FUNCTION public.fn_audit_trail('token_id');


--
-- Name: request trg_audit_request; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_audit_request AFTER INSERT OR DELETE OR UPDATE ON public.request FOR EACH ROW EXECUTE FUNCTION public.fn_audit_trail('request_id');


--
-- Name: schedule trg_audit_schedule; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_audit_schedule AFTER INSERT OR DELETE OR UPDATE ON public.schedule FOR EACH ROW EXECUTE FUNCTION public.fn_audit_trail('schedule_id');


--
-- Name: schedule_request trg_audit_schedule_request; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_audit_schedule_request AFTER INSERT OR DELETE OR UPDATE ON public.schedule_request FOR EACH ROW EXECUTE FUNCTION public.fn_audit_trail('schedule_request_id');


--
-- Name: session trg_audit_session; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_audit_session AFTER INSERT OR DELETE OR UPDATE ON public.session FOR EACH ROW EXECUTE FUNCTION public.fn_audit_trail('session_id');


--
-- Name: user trg_audit_user; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_audit_user AFTER INSERT OR DELETE OR UPDATE ON public."user" FOR EACH ROW EXECUTE FUNCTION public.fn_audit_trail('user_id');


--
-- Name: companion companion_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.companion
    ADD CONSTRAINT companion_user_id_fkey FOREIGN KEY (user_id) REFERENCES public."user"(user_id) ON DELETE CASCADE;


--
-- Name: device_token device_token_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.device_token
    ADD CONSTRAINT device_token_user_id_fkey FOREIGN KEY (user_id) REFERENCES public."user"(user_id) ON DELETE CASCADE;


--
-- Name: request request_companion_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.request
    ADD CONSTRAINT request_companion_id_fkey FOREIGN KEY (companion_id) REFERENCES public."user"(user_id) ON DELETE CASCADE;


--
-- Name: request request_visually_impaired_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.request
    ADD CONSTRAINT request_visually_impaired_id_fkey FOREIGN KEY (visually_impaired_id) REFERENCES public."user"(user_id) ON DELETE CASCADE;


--
-- Name: schedule_request schedule_request_companion_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.schedule_request
    ADD CONSTRAINT schedule_request_companion_id_fkey FOREIGN KEY (companion_id) REFERENCES public."user"(user_id) ON DELETE CASCADE;


--
-- Name: schedule_request schedule_request_schedule_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.schedule_request
    ADD CONSTRAINT schedule_request_schedule_id_fkey FOREIGN KEY (schedule_id) REFERENCES public.schedule(schedule_id) ON DELETE SET NULL;


--
-- Name: schedule_request schedule_request_visually_impaired_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.schedule_request
    ADD CONSTRAINT schedule_request_visually_impaired_id_fkey FOREIGN KEY (visually_impaired_id) REFERENCES public."user"(user_id) ON DELETE CASCADE;


--
-- Name: schedule schedule_visually_impaired_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.schedule
    ADD CONSTRAINT schedule_visually_impaired_id_fkey FOREIGN KEY (visually_impaired_id) REFERENCES public."user"(user_id) ON DELETE CASCADE;


--
-- Name: session session_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.session
    ADD CONSTRAINT session_user_id_fkey FOREIGN KEY (user_id) REFERENCES public."user"(user_id) ON DELETE CASCADE;


--
-- Name: visually_impaired visually_impaired_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.visually_impaired
    ADD CONSTRAINT visually_impaired_user_id_fkey FOREIGN KEY (user_id) REFERENCES public."user"(user_id) ON DELETE CASCADE;


--
-- Name: TABLE audit_logs; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,INSERT ON TABLE public.audit_logs TO app_user;
GRANT ALL ON TABLE public.audit_logs TO operator_user;
GRANT SELECT ON TABLE public.audit_logs TO viewer_user;


--
-- Name: TABLE companion; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.companion TO app_user;
GRANT ALL ON TABLE public.companion TO operator_user;
GRANT SELECT ON TABLE public.companion TO viewer_user;


--
-- Name: TABLE device_token; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.device_token TO app_user;
GRANT ALL ON TABLE public.device_token TO operator_user;
GRANT SELECT ON TABLE public.device_token TO viewer_user;


--
-- Name: TABLE request; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.request TO app_user;
GRANT ALL ON TABLE public.request TO operator_user;
GRANT SELECT ON TABLE public.request TO viewer_user;


--
-- Name: TABLE schedule; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.schedule TO app_user;
GRANT ALL ON TABLE public.schedule TO operator_user;
GRANT SELECT ON TABLE public.schedule TO viewer_user;


--
-- Name: TABLE schedule_request; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.schedule_request TO app_user;
GRANT ALL ON TABLE public.schedule_request TO operator_user;
GRANT SELECT ON TABLE public.schedule_request TO viewer_user;


--
-- Name: TABLE session; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.session TO app_user;
GRANT ALL ON TABLE public.session TO operator_user;
GRANT SELECT ON TABLE public.session TO viewer_user;


--
-- Name: TABLE "user"; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public."user" TO app_user;
GRANT ALL ON TABLE public."user" TO operator_user;


--
-- Name: TABLE tes; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.tes TO app_user;
GRANT ALL ON TABLE public.tes TO operator_user;
GRANT SELECT ON TABLE public.tes TO viewer_user;


--
-- Name: TABLE user_profile; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.user_profile TO app_user;
GRANT ALL ON TABLE public.user_profile TO operator_user;
GRANT SELECT ON TABLE public.user_profile TO viewer_user;


--
-- Name: TABLE v_user_profile; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.v_user_profile TO app_user;
GRANT ALL ON TABLE public.v_user_profile TO operator_user;
GRANT SELECT ON TABLE public.v_user_profile TO viewer_user;


--
-- Name: TABLE visually_impaired; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.visually_impaired TO app_user;
GRANT ALL ON TABLE public.visually_impaired TO operator_user;
GRANT SELECT ON TABLE public.visually_impaired TO viewer_user;


--
-- Name: DEFAULT PRIVILEGES FOR SEQUENCES; Type: DEFAULT ACL; Schema: public; Owner: postgres
--

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON SEQUENCES TO operator_user;


--
-- Name: DEFAULT PRIVILEGES FOR TABLES; Type: DEFAULT ACL; Schema: public; Owner: postgres
--

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT SELECT,INSERT,DELETE,UPDATE ON TABLES TO app_user;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON TABLES TO operator_user;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT SELECT ON TABLES TO viewer_user;


--
-- PostgreSQL database dump complete
--

\unrestrict SAVFfRorhOaZ0hs0uDBs7U3fume8GlKonfJQdwFxSJEtxtdjhdhKWtaju0oO97U

