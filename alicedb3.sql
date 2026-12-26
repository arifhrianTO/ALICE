-- PostgreSQL database dump
--

\restrict 0gNL2nYnHwusjDbL3kh6nQJ7TdEgmXOzscKfHmcMW0ulDwhOSUsdu2HpKLv3GBn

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
-- Name: fn_audit_dml(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_audit_dml() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
  v_actor text := COALESCE(NULLIF(current_setting('app.current_user_id', true), ''), current_user);
  v_pk    text := TG_ARGV[0];
  v_old   jsonb;
  v_new   jsonb;
  v_id    text;
BEGIN
  IF TG_OP = 'INSERT' THEN
    v_new := to_jsonb(NEW) - 'password' - 'session_token' - 'token';
    v_id  := v_new ->> v_pk;
    INSERT INTO audit_logs (actor_id, actor_type, event_type, action, object_type, object_id, result, details)
    VALUES (NULLIF(v_actor,''),'user','DATA_INSERT','INSERT_'||upper(TG_TABLE_NAME),TG_TABLE_NAME,v_id,'SUCCESS',
            jsonb_build_object('new', v_new));
    RETURN NEW;
  ELSIF TG_OP = 'UPDATE' THEN
    v_old := to_jsonb(OLD) - 'password' - 'session_token' - 'token';
    v_new := to_jsonb(NEW) - 'password' - 'session_token' - 'token';
    v_id  := v_new ->> v_pk;
    INSERT INTO audit_logs (actor_id, actor_type, event_type, action, object_type, object_id, result, details)
    VALUES (NULLIF(v_actor,''),'user','DATA_UPDATE','UPDATE_'||upper(TG_TABLE_NAME),TG_TABLE_NAME,v_id,'SUCCESS',
            jsonb_build_object('old', v_old, 'new', v_new));
    RETURN NEW;
  ELSE
    v_old := to_jsonb(OLD) - 'password' - 'session_token' - 'token';
    v_id  := v_old ->> v_pk;
    INSERT INTO audit_logs (actor_id, actor_type, event_type, action, object_type, object_id, result, details)
    VALUES (NULLIF(v_actor,''),'user','DATA_DELETE','DELETE_'||upper(TG_TABLE_NAME),TG_TABLE_NAME,v_id,'SUCCESS',
            jsonb_build_object('old', v_old));
    RETURN OLD;
  END IF;
END; $$;


ALTER FUNCTION public.fn_audit_dml() OWNER TO postgres;

SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: audit_logs; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.audit_logs (
    audit_id bigint NOT NULL,
    actor_id character varying(100),
    actor_type character varying(50),
    event_type character varying(60) NOT NULL,
    action character varying(60),
    object_type character varying(100),
    object_id character varying(100),
    route character varying(255),
    method character varying(10),
    result character varying(30) NOT NULL,
    status_code integer,
    request_id character varying(100),
    ip_address character varying(45),
    details jsonb,
    created_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP
);


ALTER TABLE public.audit_logs OWNER TO postgres;

--
-- Name: audit_logs_audit_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.audit_logs_audit_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.audit_logs_audit_id_seq OWNER TO postgres;

--
-- Name: audit_logs_audit_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.audit_logs_audit_id_seq OWNED BY public.audit_logs.audit_id;


--
-- Name: companion; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.companion (
    user_id uuid NOT NULL,
    contact_address text,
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
    day public.day_enum,
    start_date date,
    reminder_minutes smallint DEFAULT 10 NOT NULL,
    created_by public.user_role DEFAULT 'pendamping'::public.user_role NOT NULL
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
    day public.day_enum,
    start_date date,
    reminder_minutes smallint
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
    location_address text,
    temperature_c numeric,
    CONSTRAINT visually_impaired_battery_level_check CHECK (((battery_level >= 0) AND (battery_level <= 100)))
);


ALTER TABLE public.visually_impaired OWNER TO postgres;


--
-- Name: weather_alert_state; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.weather_alert_state (
    user_id uuid NOT NULL,
    last_kind text,
    last_severity text,
    last_sent_at timestamp without time zone,
    updated_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL
);


ALTER TABLE public.weather_alert_state OWNER TO postgres;

--
-- Name: audit_logs audit_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.audit_logs ALTER COLUMN audit_id SET DEFAULT nextval('public.audit_logs_audit_id_seq'::regclass);


--
-- Data for Name: audit_logs; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.audit_logs (audit_id, actor_id, actor_type, event_type, action, object_type, object_id, route, method, result, status_code, request_id, ip_address, details, created_at) FROM stdin;
1	mhs_firgi	user	TEST_AUDIT	MANUAL_TEST	audit_logs	0	/test/audit	POST	SUCCESS	200	req-4342501037-001	127.0.0.1	{"note": "record uji manual alice_db"}	2026-12-03 16:15:25.678728
3	0cbd4333-1551-48cb-bedd-1e3fe866a2cc	tunanetra	LOGIN_SUCCESS	LOGIN	user	0cbd4333-1551-48cb-bedd-1e3fe866a2cc	/api/auth/login	POST	SUCCESS	200	\N	127.0.0.1	{"auth_provider": "email"}	2026-12-03 17:55:36.569793
4	\N	unknown_or_unverified	LOGIN_FAILED	LOGIN	user	\N	/api/auth/login	POST	FAILURE	401	\N	127.0.0.1	{"reason": "invalid_credentials", "auth_provider": "email", "identifier_masked": "t***@gmail.com"}	2026-12-03 17:57:20.430748
5	81a6b55b-b784-4b1c-b222-9cb7143d67d9	user	DATA_INSERT	INSERT_REQUEST	request	94c59e33-1aa0-4e36-9646-eb1f2f1ce411	\N	\N	SUCCESS	\N	\N	\N	{"new": {"status": "Menunggu", "request_at": "2026-12-03T19:19:47.716808", "request_id": "94c59e33-1aa0-4e36-9646-eb1f2f1ce411", "companion_id": "81a6b55b-b784-4b1c-b222-9cb7143d67d9", "responded_at": null, "visually_impaired_id": "0cbd4333-1551-48cb-bedd-1e3fe866a2cc"}}	2026-12-03 19:19:47.716808
6	0cbd4333-1551-48cb-bedd-1e3fe866a2cc	user	DATA_UPDATE	UPDATE_REQUEST	request	94c59e33-1aa0-4e36-9646-eb1f2f1ce411	\N	\N	SUCCESS	\N	\N	\N	{"new": {"status": "Terhubung", "request_at": "2026-12-03T19:19:47.716808", "request_id": "94c59e33-1aa0-4e36-9646-eb1f2f1ce411", "companion_id": "81a6b55b-b784-4b1c-b222-9cb7143d67d9", "responded_at": "2026-12-03T19:19:47.834321", "visually_impaired_id": "0cbd4333-1551-48cb-bedd-1e3fe866a2cc"}, "old": {"status": "Menunggu", "request_at": "2026-12-03T19:19:47.716808", "request_id": "94c59e33-1aa0-4e36-9646-eb1f2f1ce411", "companion_id": "81a6b55b-b784-4b1c-b222-9cb7143d67d9", "responded_at": null, "visually_impaired_id": "0cbd4333-1551-48cb-bedd-1e3fe866a2cc"}}	2026-12-03 19:19:47.834321
7	81a6b55b-b784-4b1c-b222-9cb7143d67d9	user	DATA_DELETE	DELETE_REQUEST	request	94c59e33-1aa0-4e36-9646-eb1f2f1ce411	\N	\N	SUCCESS	\N	\N	\N	{"old": {"status": "Terhubung", "request_at": "2026-12-03T19:19:47.716808", "request_id": "94c59e33-1aa0-4e36-9646-eb1f2f1ce411", "companion_id": "81a6b55b-b784-4b1c-b222-9cb7143d67d9", "responded_at": "2026-12-03T19:19:47.834321", "visually_impaired_id": "0cbd4333-1551-48cb-bedd-1e3fe866a2cc"}}	2026-12-03 19:19:47.837985
8	81a6b55b-b784-4b1c-b222-9cb7143d67d9	user	DATA_INSERT	INSERT_REQUEST	request	5c0fc62b-4022-4e7b-aee2-7b04343583b2	\N	\N	SUCCESS	\N	\N	\N	{"new": {"status": "Menunggu", "request_at": "2026-12-03T19:23:09.596414", "request_id": "5c0fc62b-4022-4e7b-aee2-7b04343583b2", "companion_id": "81a6b55b-b784-4b1c-b222-9cb7143d67d9", "responded_at": null, "visually_impaired_id": "0cbd4333-1551-48cb-bedd-1e3fe866a2cc"}}	2026-12-03 19:23:09.596414
9	0cbd4333-1551-48cb-bedd-1e3fe866a2cc	user	DATA_UPDATE	UPDATE_REQUEST	request	5c0fc62b-4022-4e7b-aee2-7b04343583b2	\N	\N	SUCCESS	\N	\N	\N	{"new": {"status": "Terhubung", "request_at": "2026-12-03T19:23:09.596414", "request_id": "5c0fc62b-4022-4e7b-aee2-7b04343583b2", "companion_id": "81a6b55b-b784-4b1c-b222-9cb7143d67d9", "responded_at": "2026-12-03T19:25:52.724199", "visually_impaired_id": "0cbd4333-1551-48cb-bedd-1e3fe866a2cc"}, "old": {"status": "Menunggu", "request_at": "2026-12-03T19:23:09.596414", "request_id": "5c0fc62b-4022-4e7b-aee2-7b04343583b2", "companion_id": "81a6b55b-b784-4b1c-b222-9cb7143d67d9", "responded_at": null, "visually_impaired_id": "0cbd4333-1551-48cb-bedd-1e3fe866a2cc"}}	2026-12-03 19:25:52.724199
10	81a6b55b-b784-4b1c-b222-9cb7143d67d9	user	DATA_DELETE	DELETE_REQUEST	request	5c0fc62b-4022-4e7b-aee2-7b04343583b2	\N	\N	SUCCESS	\N	\N	\N	{"old": {"status": "Terhubung", "request_at": "2026-12-03T19:23:09.596414", "request_id": "5c0fc62b-4022-4e7b-aee2-7b04343583b2", "companion_id": "81a6b55b-b784-4b1c-b222-9cb7143d67d9", "responded_at": "2026-12-03T19:25:52.724199", "visually_impaired_id": "0cbd4333-1551-48cb-bedd-1e3fe866a2cc"}}	2026-12-03 19:40:00.542903
11	c718f4bc-bcbf-49e3-bdd5-14230c0f088c	user	UNAUTHORIZED_ACTION	UPDATE_MONITORING	visually_impaired	c718f4bc-bcbf-49e3-bdd5-14230c0f088c	/api/monitoring/me	PUT	DENIED	403	\N	::1	{"route": "/api/monitoring/me", "method": "PUT", "reason": "akun bukan tunanetra", "ip_address": "::1", "status_code": 403}	2026-12-03 20:32:38.936699
15	076c5492-fa16-4915-9926-b3890e20710a	tunanetra	LOGIN_SUCCESS	LOGIN	user	076c5492-fa16-4915-9926-b3890e20710a	/api/auth/login	POST	SUCCESS	200	\N	127.0.0.1	{"auth_provider": "email"}	2026-12-10 09:26:58.738915
16	\N	unknown_or_unverified	LOGIN_FAILED	LOGIN	user	\N	/api/auth/login	POST	FAILURE	401	\N	127.0.0.1	{"reason": "invalid_credentials", "auth_provider": "email", "identifier_masked": "d***@example.com"}	2026-12-10 09:26:58.811955
17	\N	unknown_or_unverified	LOGIN_FAILED	LOGIN	user	\N	/api/auth/login	POST	FAILURE	401	\N	127.0.0.1	{"reason": "invalid_credentials", "auth_provider": "email", "identifier_masked": "t***@example.com"}	2026-12-10 09:26:58.827597
18	\N	unknown_or_unverified	LOGIN_FAILED	LOGIN	user	\N	/api/auth/login	POST	FAILURE	401	\N	127.0.0.1	{"reason": "invalid_credentials", "auth_provider": "email", "identifier_masked": "d***@example.com"}	2026-12-10 09:27:07.650766
19	\N	unknown_or_unverified	LOGIN_FAILED	LOGIN	user	\N	/api/auth/login	POST	FAILURE	401	\N	127.0.0.1	{"reason": "invalid_credentials", "auth_provider": "email", "identifier_masked": "d***@example.com"}	2026-12-10 09:27:07.715432
20	\N	unknown_or_unverified	LOGIN_FAILED	LOGIN	user	\N	/api/auth/login	POST	FAILURE	401	\N	127.0.0.1	{"reason": "invalid_credentials", "auth_provider": "email", "identifier_masked": "d***@example.com"}	2026-12-10 09:27:07.77859
21	\N	unknown_or_unverified	LOGIN_FAILED	LOGIN	user	\N	/api/auth/login	POST	FAILURE	401	\N	127.0.0.1	{"reason": "invalid_credentials", "auth_provider": "email", "identifier_masked": "d***@example.com"}	2026-12-10 09:27:07.840471
22	\N	unknown_or_unverified	LOGIN_FAILED	LOGIN	user	\N	/api/auth/login	POST	FAILURE	401	\N	127.0.0.1	{"reason": "invalid_credentials", "auth_provider": "email", "identifier_masked": "d***@example.com"}	2026-12-10 09:27:07.904081
23	076c5492-fa16-4915-9926-b3890e20710a	tunanetra	LOGIN_SUCCESS	LOGIN	user	076c5492-fa16-4915-9926-b3890e20710a	/api/auth/login	POST	SUCCESS	200	\N	127.0.0.1	{"auth_provider": "email"}	2026-12-10 09:27:22.097781
24	\N	unknown_or_unverified	LOGIN_FAILED	LOGIN	user	\N	/api/auth/login	POST	FAILURE	401	\N	127.0.0.1	{"reason": "invalid_credentials", "auth_provider": "email", "identifier_masked": "d***@example.com"}	2026-12-10 09:28:21.668888
25	\N	unknown_or_unverified	LOGIN_FAILED	LOGIN	user	\N	/api/auth/login	POST	FAILURE	401	\N	127.0.0.1	{"reason": "invalid_credentials", "auth_provider": "email", "identifier_masked": "d***@example.com"}	2026-12-10 09:28:21.729651
26	\N	unknown_or_unverified	LOGIN_FAILED	LOGIN	user	\N	/api/auth/login	POST	FAILURE	401	\N	127.0.0.1	{"reason": "invalid_credentials", "auth_provider": "email", "identifier_masked": "d***@example.com"}	2026-12-10 09:28:21.79325
27	\N	unknown_or_unverified	LOGIN_FAILED	LOGIN	user	\N	/api/auth/login	POST	FAILURE	401	\N	127.0.0.1	{"reason": "invalid_credentials", "auth_provider": "email", "identifier_masked": "t***@example.com"}	2026-12-10 09:28:21.805138
28	\N	unknown_or_unverified	LOGIN_FAILED	LOGIN	user	\N	/api/auth/login	POST	FAILURE	401	\N	127.0.0.1	{"reason": "invalid_credentials", "auth_provider": "email", "identifier_masked": "t***@example.com"}	2026-12-10 09:28:21.817771
29	\N	unknown_or_unverified	LOGIN_FAILED	LOGIN	user	\N	/api/auth/login	POST	FAILURE	401	\N	127.0.0.1	{"reason": "invalid_credentials", "auth_provider": "email", "identifier_masked": "t***@example.com"}	2026-12-10 09:28:21.82874
30	073d115a-fb8a-4c46-b934-92965b73736c	tunanetra	LOGIN_SUCCESS	LOGIN	user	073d115a-fb8a-4c46-b934-92965b73736c	/api/auth/login	POST	SUCCESS	200	\N	127.0.0.1	{"auth_provider": "email"}	2026-12-10 09:47:53.009683
31	\N	unknown_or_unverified	LOGIN_FAILED	LOGIN	user	\N	/api/auth/login	POST	FAILURE	401	\N	127.0.0.1	{"reason": "invalid_credentials", "auth_provider": "email", "identifier_masked": "d***@example.com"}	2026-12-10 09:49:40.110583
32	\N	unknown_or_unverified	LOGIN_FAILED	LOGIN	user	\N	/api/auth/login	POST	FAILURE	401	\N	127.0.0.1	{"reason": "invalid_credentials", "auth_provider": "email", "identifier_masked": "d***@gmail.com"}	2026-12-10 09:57:08.360005
33	91bffc82-c256-410a-90d2-5649e72f8ba3	pendamping	LOGIN_SUCCESS	LOGIN	user	91bffc82-c256-410a-90d2-5649e72f8ba3	/api/auth/login	POST	SUCCESS	200	\N	127.0.0.1	{"auth_provider": "email"}	2026-12-10 10:44:20.140472
34	55256bac-c95f-490d-b3f5-9cada10ca943	tunanetra	LOGIN_SUCCESS	LOGIN	user	55256bac-c95f-490d-b3f5-9cada10ca943	/api/auth/login	POST	SUCCESS	200	\N	127.0.0.1	{"auth_provider": "email"}	2026-12-10 11:01:45.115058
35	65368563-5a7a-444b-81a1-b3e42a575041	user	DATA_INSERT	INSERT_REQUEST	request	911d67ec-655a-4d89-83ae-17e8884aaafa	\N	\N	SUCCESS	\N	\N	\N	{"new": {"status": "Menunggu", "request_at": "2026-12-10T14:07:01.672688", "request_id": "911d67ec-655a-4d89-83ae-17e8884aaafa", "companion_id": "65368563-5a7a-444b-81a1-b3e42a575041", "responded_at": null, "visually_impaired_id": "36a39c5b-1206-4903-99b9-c24d1bcef747"}}	2026-12-10 14:07:01.672688
36	36a39c5b-1206-4903-99b9-c24d1bcef747	user	DATA_UPDATE	UPDATE_REQUEST	request	911d67ec-655a-4d89-83ae-17e8884aaafa	\N	\N	SUCCESS	\N	\N	\N	{"new": {"status": "Terhubung", "request_at": "2026-12-10T14:07:01.672688", "request_id": "911d67ec-655a-4d89-83ae-17e8884aaafa", "companion_id": "65368563-5a7a-444b-81a1-b3e42a575041", "responded_at": "2026-12-10T14:07:35.376477", "visually_impaired_id": "36a39c5b-1206-4903-99b9-c24d1bcef747"}, "old": {"status": "Menunggu", "request_at": "2026-12-10T14:07:01.672688", "request_id": "911d67ec-655a-4d89-83ae-17e8884aaafa", "companion_id": "65368563-5a7a-444b-81a1-b3e42a575041", "responded_at": null, "visually_impaired_id": "36a39c5b-1206-4903-99b9-c24d1bcef747"}}	2026-12-10 14:07:35.376477
37	65368563-5a7a-444b-81a1-b3e42a575041	user	DATA_DELETE	DELETE_REQUEST	request	911d67ec-655a-4d89-83ae-17e8884aaafa	\N	\N	SUCCESS	\N	\N	\N	{"old": {"status": "Terhubung", "request_at": "2026-12-10T14:07:01.672688", "request_id": "911d67ec-655a-4d89-83ae-17e8884aaafa", "companion_id": "65368563-5a7a-444b-81a1-b3e42a575041", "responded_at": "2026-12-10T14:07:35.376477", "visually_impaired_id": "36a39c5b-1206-4903-99b9-c24d1bcef747"}}	2026-12-10 14:11:53.549729
\.


--
-- Data for Name: companion; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.companion (user_id, contact_address, phone_number) FROM stdin;
64afbdae-d3a1-41cd-be7a-26c2205581ea	v1:vKfvAsR+VC8f6E1i2hpESQTEMoDEv0O40mgFTsPKLkZc	v1:EWHVnllG+56TPeowY/yZ9lTYAC56yCfyGw6X0lUaXpG1pvlZtec=
ae5e10ca-252d-4d7f-8366-9f7736de3c2d	v1:eh9xwp6eZKZgNHSuybdVwcosXZCjDiLsMPom9MHrZ2cX8ao=	v1:zBT3bKnAJQ7zl0rZi1XR7nsC/9m9v8i7I2/C6mcXeXtadh4gGA==
425b6201-3b57-464f-bb6b-f1ad528211b8	v1:4kyUiGnkarP2Qs2KLsmhrmnfEEakbH0VcmJ3vXHhgYze	v1:ESRb4jmgJgWwTBxbZTqqVDgUiFY6iSPrj6x2E5mBWm2Zp3CTiQ==
81a6b55b-b784-4b1c-b222-9cb7143d67d9	v1:nKWBbj2xN/UkbJryKfgVtwba7tWwcHEZq4OgJIlcUWFZhT16	v1:v3ZAn7EDcmRJUKoYAiafVBbPH04254JFAelgh+nP7HLf5pD8a5Q=
a56efc68-2dfb-4f0f-b458-95a429375b09	v1:WmRNoYuc+ximR87rnb8drhMziUklRuIzCzOnu2L/GbU=	v1:jeGMr2buG5x7I/2ubxyqP7O+9ssWzCMfqpWrGRwilFVoio+GtvhcIr58
f3645332-b8cf-47e4-a714-e31988bc8ccf	v1:SI0pDpaK4wsaLctOEmBZ8Ve9R07LK3+VRSySGumvpp61	v1:+ViCfy3P8I70K6HPYDdtyhhKLjv/m9w0E8xqWDpA0iE8e0LggEtfMag=
c718f4bc-bcbf-49e3-bdd5-14230c0f088c	v1:dKodfT2HaGkDJrdXhUzrWpja2SnXx4iZGvOr9yKbVZGwa6YlihtXQw==	v1:BRt65lvT8pB4IWznpXnBi+G1bfYpHMRCw+3dfwAaDrtTh/AkY6chYQ==
91bffc82-c256-410a-90d2-5649e72f8ba3	v1:16JrimxmWmE6I6khRdXfYbQm4XJCicMrb51gXp2DslCS	v1:nPWhvb4yQykY9SDzcEABIgYLEQXXqMW1BNHW6d138uVosHtZjoVO2g==
65368563-5a7a-444b-81a1-b3e42a575041	\N	\N
\.


--
-- Data for Name: device_token; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.device_token (token_id, user_id, token, platform, upload_at) FROM stdin;
1d9fd16b-28b4-46fb-a785-a90efe220d81	fb207f77-ac21-4c0b-be6d-2e0541693315	fgwkioMTSoaEbiKGd8Tim2:APA91bHj31Z4sWl0qp1lVJu8TxsVDS53wsDhd0V9EQAeMyjV7_CvFG9kZXXIvzbbdd8SAZzwYs-iqe7J9VGDy8w2W9fZllcWFCdgiWc08kxuTYreGul0Wbc	android	2026-11-23 17:03:11.632971
cf5d827a-fe50-4b81-97cf-4f926cfb4075	d912a77c-9c04-467d-a275-3c02a7af1d24	dG7tDyyhQJmWYmyl6kVW8E:APA91bFNtANm4tO0FWYM8CEV0hNJdl2yKY3QNrRbrr0oEGF7OlZn_PQnxZC2Hto0c1Aq3FBZhtIzPu5yvz1WpjVS6CBAMdrBt7pN_W0EBJ8hv4xz5ZQ6eF8	android	2026-12-02 12:09:42.86664
fecde96a-30e2-4e85-b9cb-529717c1fc36	d912a77c-9c04-467d-a275-3c02a7af1d24	e6g1iXeSRr-3Z_xbtLX_Pq:APA91bEavpifO2KL2toefZ2ysCaTQoOUCqFKJo4sd--qtd7ua9Hs6vYXUW1JqoGoL6MFgsCwqp5NGCx6t-_SFCuFF7r11DFm--0gS_zgyVQj0mjl-QLZ_XM	android	2026-12-11 08:30:37.190936
\.


--
-- Data for Name: request; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.request (request_id, visually_impaired_id, companion_id, status, request_at, responded_at) FROM stdin;
8794dabc-0500-4a7b-ba83-6d580df786df	fb207f77-ac21-4c0b-be6d-2e0541693315	a56efc68-2dfb-4f0f-b458-95a429375b09	Terhubung	2026-11-23 21:05:40.955419	2026-11-23 21:08:39.662175
571c6936-dc1b-4c8c-a6c1-673ae585e703	fb207f77-ac21-4c0b-be6d-2e0541693315	f3645332-b8cf-47e4-a714-e31988bc8ccf	Terhubung	2026-12-02 16:31:55.477931	2026-12-02 16:32:22.346959
\.


--
-- Data for Name: schedule; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.schedule (schedule_id, visually_impaired_id, title, repeat_type, "time", day, start_date, reminder_minutes) FROM stdin;
d0ed4801-63e3-4ead-86ea-36e67c67abae	fb207f77-ac21-4c0b-be6d-2e0541693315	Main	Setiap minggu	00:00:00	Rabu	2026-12-02	10
d902f2a6-6f60-4bc0-8b91-99aafdebba2b	36a39c5b-1206-4903-99b9-c24d1bcef747	Hhvvff	Setiap minggu	16:09:00	Kamis	2026-12-10	10
\.


--
-- Data for Name: schedule_request; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.schedule_request (schedule_request_id, visually_impaired_id, companion_id, schedule_id, action, submission_status, title, repeat_type, "time", day, start_date, reminder_minutes) FROM stdin;
1324a2cb-2452-4d93-baa9-9bf9c7578247	fb207f77-ac21-4c0b-be6d-2e0541693315	f3645332-b8cf-47e4-a714-e31988bc8ccf	d0ed4801-63e3-4ead-86ea-36e67c67abae	Tambah	Disetujui	Main	Setiap minggu	00:00:00	Rabu	2026-12-02	\N
3646314d-da15-4093-b296-2a56bedff2e0	fb207f77-ac21-4c0b-be6d-2e0541693315	f3645332-b8cf-47e4-a714-e31988bc8ccf	\N	Tambah	Ditolak	Hyh	Setiap minggu	12:00:00	Kamis	2026-12-03	\N
77db1111-8b02-4c15-9d90-f8046e7b2479	36a39c5b-1206-4903-99b9-c24d1bcef747	65368563-5a7a-444b-81a1-b3e42a575041	d902f2a6-6f60-4bc0-8b91-99aafdebba2b	Tambah	Disetujui	Hhvvff	Setiap minggu	16:09:00	Kamis	2026-12-10	\N
\.


--
-- Data for Name: session; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.session (session_id, user_id, session_token, request_at, expired_at) FROM stdin;
4cee79c1-69b7-458c-a3f6-e4de66cfd775	0cbd4333-1551-48cb-bedd-1e3fe866a2cc	2a11b7969b69950fb3d7d65ab8b5c1eaa26228358ecd7c3cf64738c6e7213aa5	2026-12-03 15:00:14.578773	2026-12-04 15:00:14.578711
0b73149b-c6e9-4af9-80bf-516ae8f63ffd	0cbd4333-1551-48cb-bedd-1e3fe866a2cc	cb8cd90ba1725514f9cea6be41996ae6be627dc717c7eaf6602ce0752854fca8	2026-12-03 15:15:27.202405	2026-12-04 15:15:27.202308
2ad257ad-fc5e-4704-943e-25fa1c8531d4	0cbd4333-1551-48cb-bedd-1e3fe866a2cc	28fcd96e27626a53d432273000851e9a4fcaa8ccba877c345f97677b88f09289	2026-12-03 17:55:36.564132	2026-12-04 17:55:36.564082
ebefed61-8d22-45cf-9549-4c5a1a36dbe2	64afbdae-d3a1-41cd-be7a-26c2205581ea	38ce9a0f997eaefff0b1c8234c6cdf9ac3b7864e4bb87e4c4a85e1e3b3b25669	2026-11-01 16:31:13.853958	2026-11-02 16:31:13.853936
b74dd149-366a-43bb-bb89-933949617261	ae5e10ca-252d-4d7f-8366-9f7736de3c2d	a945923cf06e2b9a885a976c347581d721169e663329b05e6778d9e6bebb2246	2026-11-01 16:37:02.89081	2026-11-02 16:37:02.890779
9edb6d74-ae2f-488c-8798-820e428b4c8b	425b6201-3b57-464f-bb6b-f1ad528211b8	8e84cf47bc0bb4382d472a499fafa3772cab2afcf8d1c82982dff49648cb56e3	2026-11-01 18:15:27.618798	2026-11-02 18:15:27.618752
7b60ce77-728e-4eaa-ab5c-3cfada8261dc	64afbdae-d3a1-41cd-be7a-26c2205581ea	2a1eb14740f203d1811cacdb71f3c830665271e1f7ca622916017cfe6215464f	2026-11-02 11:40:22.631794	2026-11-03 11:40:22.631676
f572be4c-fee9-48dd-b040-e340624a9a5d	81a6b55b-b784-4b1c-b222-9cb7143d67d9	23a825817eab24674226c22286672adc6a50ce49e5208c529744c975c1608293	2026-11-03 21:38:37.012524	2026-11-04 21:38:37.012491
dee0fa3c-e727-4a95-8d9a-f83b9bf5e9cc	64afbdae-d3a1-41cd-be7a-26c2205581ea	90bc2e6d613d8c90703b6a29042981a0a6dcde95a1ea8c48ead560af882379b7	2026-11-03 21:42:25.292628	2026-11-04 21:42:25.29249
cf78bbd2-0b4d-48fb-989e-c5fa677b8380	64afbdae-d3a1-41cd-be7a-26c2205581ea	cab3bab5a53949635072c25d9756f57f0f8632b36bbb8a7a8116d565a4629e98	2026-11-03 21:49:07.061543	2026-11-04 21:49:07.061344
39875372-2159-4e3d-aae1-c4b698582cf2	ae5e10ca-252d-4d7f-8366-9f7736de3c2d	ec8aaf521796649687b6939df0174fe1da762c30ce40d63ed4782bdf8bd6b543	2026-11-03 22:23:56.150784	2026-11-04 22:23:56.150415
66eb8b30-07d2-4bf7-9930-870ce91115ee	64afbdae-d3a1-41cd-be7a-26c2205581ea	6a89264a26c3f68e3ef44ea836c28357529a3f96160b205a3b2cd029118365bc	2026-11-03 22:37:12.813191	2026-11-04 22:37:12.813018
580c618e-ef72-42bf-9967-db090ac7bfb0	ae5e10ca-252d-4d7f-8366-9f7736de3c2d	c1df291dba4562095b339e9183e1dc97260cc56b2731a53cdeab7d706aa8fe04	2026-11-03 23:17:02.337804	2026-11-04 23:17:02.337193
1dea2435-8c31-42ca-9250-1a27088d7c08	a56efc68-2dfb-4f0f-b458-95a429375b09	24c839c9aa8069a1915fe6913623ce06d11c388008b1aabe267c4c3cbd788767	2026-11-06 17:14:58.102099	2026-11-07 17:14:58.102024
de9a2e66-08d1-4be1-9115-a5fe588cc5cb	a56efc68-2dfb-4f0f-b458-95a429375b09	72ec8173812b28cfbc7a9a2eabbf90bdf1cd063f57472de6fae019cd09f4fbdb	2026-11-06 17:30:47.99637	2026-11-07 17:30:47.996306
7fdc8f12-1464-4797-b138-deb9f9dcf98d	a56efc68-2dfb-4f0f-b458-95a429375b09	c0637714cd0e1b71b1c99f5277ed51240bac6eed0a3edb1f466f24001cc26bb0	2026-11-18 18:41:38.226009	2026-11-19 18:41:38.225974
82c28407-efb5-4c5e-9834-8af5b214bca3	a56efc68-2dfb-4f0f-b458-95a429375b09	0a3a265f578d4a345f97ddc914ae839305944e8304858dd4bdc9baab9cd3c066	2026-11-18 18:41:47.080661	2026-11-19 18:41:47.080632
0a219a70-e0d2-4da1-b82e-9961c29b1bd2	a56efc68-2dfb-4f0f-b458-95a429375b09	fc8192321087d1d075f046a7d2612ad938960ec66207c6dead6ab68d8d39c445	2026-11-18 18:41:55.131203	2026-11-19 18:41:55.131174
07e5f4ce-517a-4a5b-99fe-36e249e0a11f	a56efc68-2dfb-4f0f-b458-95a429375b09	7c853968d28aacc8956777f1ce76526977ffc311172d613ed50d585981b2c6ae	2026-11-18 19:11:50.878599	2026-11-19 19:11:50.878565
b9f4bf52-c39d-4a85-8918-82ead5afc493	a56efc68-2dfb-4f0f-b458-95a429375b09	1693acf96cfd019db9630811a1db8645e6ee4afdfef9f77e01ca24413f53582b	2026-11-18 19:16:01.838464	2026-11-19 19:16:01.838435
e33a3946-b52f-4bad-a0f4-286a1ffcf70a	a56efc68-2dfb-4f0f-b458-95a429375b09	0c3fcd4fe167217a7706ca0ac20217816ca22526e55f60e3d78169e1e27d675a	2026-11-18 19:17:47.07454	2026-11-19 19:17:47.074509
b4510e8b-6412-40d6-a2bf-4d0eef4df167	0cbd4333-1551-48cb-bedd-1e3fe866a2cc	53e3d8228b956e01118b743033b49c6ccd816f5406315b368e5e57024dea2340	2026-11-18 19:22:21.749241	2026-11-19 19:22:21.749223
42cbba76-f130-4785-8033-1da00c949cd8	a56efc68-2dfb-4f0f-b458-95a429375b09	963b8fa35fda3515181add7f35036055b8cb532f945c0ede2b08ae5a4224620c	2026-11-20 13:59:25.903828	2026-11-21 13:59:25.903802
b2bf5d8b-4d19-4b91-a554-bf0fd84df77f	a56efc68-2dfb-4f0f-b458-95a429375b09	012053afad647f12c3a35b176bb41a9612f3bca06ca17f6b39326537e3e57490	2026-11-20 14:02:06.174049	2026-11-21 14:02:06.174028
b50affbd-a8e4-41e6-b238-b8d7d8c686bb	a56efc68-2dfb-4f0f-b458-95a429375b09	1e0e1e69d66647a0524f8a1a141d0aca361ca3198110fc473850263ea205e5f7	2026-11-20 14:45:23.7902	2026-11-21 14:45:23.79017
fe3aefa2-b734-431a-8b5f-d9a6201b71ae	a56efc68-2dfb-4f0f-b458-95a429375b09	2d4d475342bcaa7651faca6acb8ce80ebdb65930d9f3d5bf52391f93234b2fd5	2026-11-20 15:14:42.393478	2026-11-21 15:14:42.393445
6108e314-d4bc-4b3c-9f3c-09f9b3d844d9	fb207f77-ac21-4c0b-be6d-2e0541693315	787ead00e081831ca783938084c5ecdad0f4b859d6e5f068fdbe4b4b634401a5	2026-11-23 17:03:11.475539	2026-11-24 17:03:11.475483
0d4fcb08-3c9b-4484-9f8a-6f72f7eadc4a	a56efc68-2dfb-4f0f-b458-95a429375b09	159066e34bdf484dd06dbbf3981399ec4830550be0e87c211dd92f287fc8885e	2026-11-23 19:45:25.044493	2026-11-24 19:45:25.04447
756cf9ac-4ffa-42ae-a869-d65aa8d2f58c	d912a77c-9c04-467d-a275-3c02a7af1d24	03077837ae222736f17da8c916636b8d26c435de327a2a400102460483837257	2026-11-25 13:18:35.699636	2026-11-26 13:18:35.69961
ccf6bfee-4796-4f84-89cd-4c43cf56fea7	b641ba8a-78f9-405c-a3ad-f0a6654bc2b6	bd30b047e289b0dc5e95f0babaef4ae49a54c0e031f3d68b458182aee684d273	2026-11-26 22:54:18.509611	2026-11-27 22:54:18.509587
14712892-a04e-495b-ba63-e417c36144e8	d912a77c-9c04-467d-a275-3c02a7af1d24	29c399137125c5ae144a3b6e9ce1b1eaaa84dfa7930073f5dc3f64da49c60513	2026-12-02 12:09:42.821513	2026-12-03 12:09:42.821469
c5870c09-6cc4-4d87-a3c4-ed4ada9d179d	f3645332-b8cf-47e4-a714-e31988bc8ccf	cb5dac21d9559889d7270dfae24325f7e667e14c0f7a590125767c6c40acc4dd	2026-12-02 16:35:04.781536	2026-12-03 16:35:04.781475
999c4adb-3d74-41e9-a6f0-fa83ffea03c6	c718f4bc-bcbf-49e3-bdd5-14230c0f088c	3fd5e8648d28aee02c1453dc825accbb484c8792bcd5b433e9f9524a8fc5b455	2026-12-03 20:21:34.672668	2026-12-04 20:21:34.672037
9d53023d-166a-43a8-84dd-eab80b6f8c34	076c5492-fa16-4915-9926-b3890e20710a	6dfcded41de97277e588500a294cdcde27bd293b3b613c37830f4f284b3c5c4d	2026-12-10 09:26:58.665379	2026-12-11 09:26:58.665358
0688fed5-7d82-4fcf-b51f-0f50d6d417b8	076c5492-fa16-4915-9926-b3890e20710a	3af486323d2d79068e9136e4bcfcde6ac1815a0b011997c4b7dc4a042cc6f24c	2026-12-10 09:26:58.735897	2026-12-11 09:26:58.735814
b655a8ca-a144-4efa-8615-b5c30e08c257	076c5492-fa16-4915-9926-b3890e20710a	06a7581088454874bf76e45f296b78fb1befa0ae736a2fc56f642a74fae1d1a0	2026-12-10 09:27:22.095987	2026-12-11 09:27:22.095927
c1643f9e-f4c6-4c7c-86c3-604d08576305	073d115a-fb8a-4c46-b934-92965b73736c	e6d317aff5f47fafa4e806d301e092c2a7302e281d3e64944a97f496e8911dfb	2026-12-10 09:43:03.7336	2026-12-11 09:43:03.733534
b98b4a35-cdf6-4a28-b2c3-e2ac3174c075	073d115a-fb8a-4c46-b934-92965b73736c	bdfeb72b61ba3375c67756f854ceafbfd78206f5bf3984627cb6e9d291af4190	2026-12-10 09:47:53.002658	2026-12-11 09:47:53.002606
23144de4-19c8-4a8b-89c2-b19b780a5062	91bffc82-c256-410a-90d2-5649e72f8ba3	8d04069e77353dfd4a8a0875b4f98110f9975f9b984c29e9e38d98797498be02	2026-12-10 10:38:31.373583	2026-12-11 10:38:31.373558
539c8564-a63f-48ec-a5a4-0b99f42d8120	91bffc82-c256-410a-90d2-5649e72f8ba3	c06367a4c94bccb5af80f3c3bbbd5423f762cf23e31765496caf3cd39880a35d	2026-12-10 10:44:20.136953	2026-12-11 10:44:20.13688
9864558c-ff66-45d6-89c9-768155efa64e	55256bac-c95f-490d-b3f5-9cada10ca943	82e36d91d99e92e560a0bf9730a23aa649fd4b467a4da03d15b6611d47425128	2026-12-10 10:59:42.160051	2026-12-11 10:59:42.160027
d2aa0c79-a231-4a84-a155-58b3d58f2819	55256bac-c95f-490d-b3f5-9cada10ca943	31a17784e3da842052a77278c216464c41b0234f09ec3dc1708993614f611706	2026-12-10 11:01:45.100256	2026-12-11 11:01:45.100202
45764bb8-c74e-407c-86df-8022fe73084c	d912a77c-9c04-467d-a275-3c02a7af1d24	79a3b8494979626d714c17ab65144953fc9631834cbb78f5fa0852e53de5a2e5	2026-12-11 08:30:37.040167	2026-12-12 08:30:37.040143
\.


--
-- Data for Name: user; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public."user" (user_id, role, email, password, auth_provider, name, provider_id) FROM stdin;
64afbdae-d3a1-41cd-be7a-26c2205581ea	pendamping	user1@gmail.com	$2a$10$WIlGGZJEuj.2ejlDMRzwceOTFUvGYHpfcKy.DSngdHYQxek2/uVw.	email	user1	\N
ae5e10ca-252d-4d7f-8366-9f7736de3c2d	pendamping	user2@gmail.com	$2a$10$yUHnUxXfPiQHGDXFK9n/OuzguP8WbRyksltLjD6zEsF9hVI.1oVPq	email	user2	\N
425b6201-3b57-464f-bb6b-f1ad528211b8	pendamping	tes@gmail.com	$2a$10$M6uoh4VvOpZ3eQZU.lBHKuTOeP7vGzWhuq0YNIly5BXjdQyKP.0iC	email	tes	\N
81a6b55b-b784-4b1c-b222-9cb7143d67d9	pendamping	firgi@gmail.com	$2a$10$dZCUwFUfpcUKuowvloinI.F3xhbuxSsB4VIGdkTpZiXh.H1v06Rc.	email	Firgi	\N
a56efc68-2dfb-4f0f-b458-95a429375b09	pendamping	tumbalaj57@gmail.com	\N	google	Tumbal Aj	\N
0cbd4333-1551-48cb-bedd-1e3fe866a2cc	tunanetra	tunanetra1@gmail.com	$2a$10$UcftoPTicIzstA028DoVDeSo2egf5Fg9YwqxnQbUEdkaIjq5kaV5S	email	Tunanetra Satu	\N
fb207f77-ac21-4c0b-be6d-2e0541693315	tunanetra	alaen5300@gmail.com	\N	google	Agak Laen	114376622093476073160
d912a77c-9c04-467d-a275-3c02a7af1d24	tunanetra	firgiwardanas257@gmail.com	\N	google	Firgi Wardanas	114290764366404494740
b641ba8a-78f9-405c-a3ad-f0a6654bc2b6	tunanetra	praktikum-1795708458@example.com	$2a$10$MH9NFF5zWvr66TUmdFGx7eEEhLOb2ciJ86lcX5/lhSmCz8JAUBpKG	email	Akun Praktikum	\N
f3645332-b8cf-47e4-a714-e31988bc8ccf	pendamping	aakunntumbal726@gmail.com	$2a$10$cz5Tva6PCjAraU2YLNdlj.Tcs07GEbFf9UduRBreSbrVFNd90MAsK	email	user1	\N
7cefaf4e-bf32-461c-a3c0-3ddbec86916b	tunanetra	lenteracahaya111@gmail.com	\N	google	Lentera	109713450664636056520
c718f4bc-bcbf-49e3-bdd5-14230c0f088c	pendamping	pendamping.uji1@example.com	$2a$10$3lAHgXd.8B69CianNWw89O2Cj.qbFTEiJQCAksZWLCFomsdeTA3fO	email	Pendamping Uji	\N
076c5492-fa16-4915-9926-b3890e20710a	tunanetra	dummy.tim1.4342501037@example.com	$2a$10$bQbmmZ01s1ZsQ3TxRGfzW.7smK7nRsIfjhnCTvWu1ONz3SH4/rHlS	email	Dummy Tim 1 4342501037	\N
073d115a-fb8a-4c46-b934-92965b73736c	tunanetra	dummy.tim2.4342501037@example.com	$2a$10$OvY0RvjLKvFGjbXns.Z7l.MkVpeiD8IWt89Vf5V4yhr8GIy.r.RNm	email	Dummy Tim 1	\N
91bffc82-c256-410a-90d2-5649e72f8ba3	pendamping	dummy.pendamping3.4342501037@example.com	$2a$10$rLSyoS9Wvg9Rtiak1ZsdhusihDuGZjD1F2Td67BsRTDLwyDTYEDlm	email	Dummy Pendamping Tim	\N
55256bac-c95f-490d-b3f5-9cada10ca943	tunanetra	dummy.tunanetra.4342501037@example.com	$2a$10$nJHq7389lgOImdc8IpiR9.y6cmxV6N5L.evYNcvNWVxVZAoJ8XzbO	email	Dummy Tunanetra Tim	\N
36a39c5b-1206-4903-99b9-c24d1bcef747	tunanetra	mrznbl2007@gmail.com	\N	google	Mirza Nabil	109202886595588036377
65368563-5a7a-444b-81a1-b3e42a575041	pendamping	rohan333ok@gmail.com	\N	google	rohan334	104050063760221254959
\.


--
-- Data for Name: visually_impaired; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.visually_impaired (user_id, latitude, longitude, battery_level, last_seen_at, location_address, temperature_c) FROM stdin;
0cbd4333-1551-48cb-bedd-1e3fe866a2cc	\N	\N	\N	\N	\N	\N
b641ba8a-78f9-405c-a3ad-f0a6654bc2b6	\N	\N	\N	\N	\N	\N
fb207f77-ac21-4c0b-be6d-2e0541693315	1.0359456	103.9742222	23	2026-12-03 04:49:44.695249	Blok C, Sungai Langkai, Kecamatan Sagulung, Kota Batam, Kepulauan Riau, 29472	35.3
7cefaf4e-bf32-461c-a3c0-3ddbec86916b	1.119495	104.0481307	12	2026-12-02 14:47:01.898521	Teluk Tering, Kecamatan Batam Kota, Kota Batam, Kepulauan Riau, 29444	36.8
076c5492-fa16-4915-9926-b3890e20710a	\N	\N	\N	\N	\N	\N
073d115a-fb8a-4c46-b934-92965b73736c	\N	\N	\N	\N	\N	\N
55256bac-c95f-490d-b3f5-9cada10ca943	\N	\N	\N	\N	\N	\N
36a39c5b-1206-4903-99b9-c24d1bcef747	\N	\N	\N	\N	\N	\N
d912a77c-9c04-467d-a275-3c02a7af1d24	1.1184296	104.0471293	15	2026-12-11 08:42:00.873622	Teluk Tering, Kecamatan Batam Kota, Kota Batam, Kepulauan Riau, 29444	29.6
\.


--
-- Name: audit_logs_audit_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.audit_logs_audit_id_seq', 37, true);


--
-- Name: audit_logs audit_logs_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.audit_logs
    ADD CONSTRAINT audit_logs_pkey PRIMARY KEY (audit_id);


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
-- Name: weather_alert_state weather_alert_state_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.weather_alert_state
    ADD CONSTRAINT weather_alert_state_pkey PRIMARY KEY (user_id);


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
-- Name: request trg_audit_request; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_audit_request AFTER INSERT OR DELETE OR UPDATE ON public.request FOR EACH ROW EXECUTE FUNCTION public.fn_audit_dml('request_id');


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
-- Name: weather_alert_state weather_alert_state_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.weather_alert_state
    ADD CONSTRAINT weather_alert_state_user_id_fkey FOREIGN KEY (user_id) REFERENCES public."user"(user_id) ON DELETE CASCADE;


--
-- Name: SCHEMA public; Type: ACL; Schema: -; Owner: pg_database_owner
--

GRANT USAGE ON SCHEMA public TO app_user;
GRANT USAGE ON SCHEMA public TO operator_user;
GRANT USAGE ON SCHEMA public TO viewer_user;


--
-- Name: TABLE audit_logs; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.audit_logs TO app_user;
GRANT SELECT,INSERT,UPDATE ON TABLE public.audit_logs TO operator_user;
GRANT SELECT ON TABLE public.audit_logs TO viewer_user;


--
-- Name: SEQUENCE audit_logs_audit_id_seq; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,USAGE ON SEQUENCE public.audit_logs_audit_id_seq TO app_user;
GRANT SELECT,USAGE ON SEQUENCE public.audit_logs_audit_id_seq TO operator_user;


--
-- Name: TABLE companion; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.companion TO app_user;
GRANT SELECT,INSERT,UPDATE ON TABLE public.companion TO operator_user;
GRANT SELECT ON TABLE public.companion TO viewer_user;


--
-- Name: TABLE device_token; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.device_token TO app_user;
GRANT SELECT,INSERT,UPDATE ON TABLE public.device_token TO operator_user;
GRANT SELECT ON TABLE public.device_token TO viewer_user;


--
-- Name: TABLE request; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.request TO app_user;
GRANT SELECT,INSERT,UPDATE ON TABLE public.request TO operator_user;
GRANT SELECT ON TABLE public.request TO viewer_user;


--
-- Name: TABLE schedule; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.schedule TO app_user;
GRANT SELECT,INSERT,UPDATE ON TABLE public.schedule TO operator_user;
GRANT SELECT ON TABLE public.schedule TO viewer_user;


--
-- Name: TABLE schedule_request; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.schedule_request TO app_user;
GRANT SELECT,INSERT,UPDATE ON TABLE public.schedule_request TO operator_user;
GRANT SELECT ON TABLE public.schedule_request TO viewer_user;


--
-- Name: TABLE session; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.session TO app_user;
GRANT SELECT,INSERT,UPDATE ON TABLE public.session TO operator_user;
GRANT SELECT ON TABLE public.session TO viewer_user;


--
-- Name: TABLE "user"; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public."user" TO app_user;
GRANT SELECT,INSERT,UPDATE ON TABLE public."user" TO operator_user;
GRANT SELECT ON TABLE public."user" TO viewer_user;


--
-- Name: TABLE v_user_profile; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.v_user_profile TO app_user;
GRANT SELECT,INSERT,UPDATE ON TABLE public.v_user_profile TO operator_user;
GRANT SELECT ON TABLE public.v_user_profile TO viewer_user;


--
-- Name: TABLE visually_impaired; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.visually_impaired TO app_user;
GRANT SELECT,INSERT,UPDATE ON TABLE public.visually_impaired TO operator_user;
GRANT SELECT ON TABLE public.visually_impaired TO viewer_user;


--
-- Name: TABLE weather_alert_state; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.weather_alert_state TO app_user;
GRANT SELECT,INSERT,UPDATE ON TABLE public.weather_alert_state TO operator_user;
GRANT SELECT ON TABLE public.weather_alert_state TO viewer_user;


--
-- Name: DEFAULT PRIVILEGES FOR SEQUENCES; Type: DEFAULT ACL; Schema: public; Owner: postgres
--

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT SELECT,USAGE ON SEQUENCES TO app_user;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT SELECT,USAGE ON SEQUENCES TO operator_user;


--
-- Name: DEFAULT PRIVILEGES FOR TABLES; Type: DEFAULT ACL; Schema: public; Owner: postgres
--

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT SELECT,INSERT,DELETE,UPDATE ON TABLES TO app_user;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT SELECT,INSERT,UPDATE ON TABLES TO operator_user;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT SELECT ON TABLES TO viewer_user;


--
-- PostgreSQL database dump complete
--

\unrestrict 0gNL2nYnHwusjDbL3kh6nQJ7TdEgmXOzscKfHmcMW0ulDwhOSUsdu2HpKLv3GBn

