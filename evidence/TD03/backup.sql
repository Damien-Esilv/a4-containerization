--
-- PostgreSQL database dump
--

\restrict dZh3j95ajERbUrVCFYKDs9nQrbISuEgoW8IBx2e0JKc2zgB3NTXc2HQsANXRq9G

-- Dumped from database version 16.15
-- Dumped by pg_dump version 16.15

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: items; Type: TABLE; Schema: public; Owner: delivery_user
--

CREATE TABLE public.items (
    id bigint NOT NULL,
    name character varying(120) NOT NULL,
    created_at timestamp with time zone DEFAULT CURRENT_TIMESTAMP NOT NULL
);


ALTER TABLE public.items OWNER TO delivery_user;

--
-- Name: items_id_seq; Type: SEQUENCE; Schema: public; Owner: delivery_user
--

CREATE SEQUENCE public.items_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.items_id_seq OWNER TO delivery_user;

--
-- Name: items_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: delivery_user
--

ALTER SEQUENCE public.items_id_seq OWNED BY public.items.id;


--
-- Name: lab_marker; Type: TABLE; Schema: public; Owner: delivery_user
--

CREATE TABLE public.lab_marker (
    id integer NOT NULL,
    note text
);


ALTER TABLE public.lab_marker OWNER TO delivery_user;

--
-- Name: items id; Type: DEFAULT; Schema: public; Owner: delivery_user
--

ALTER TABLE ONLY public.items ALTER COLUMN id SET DEFAULT nextval('public.items_id_seq'::regclass);


--
-- Data for Name: items; Type: TABLE DATA; Schema: public; Owner: delivery_user
--

COPY public.items (id, name, created_at) FROM stdin;
1	td03-api-item	2026-11-28 21:01:41.955698+00
\.


--
-- Data for Name: lab_marker; Type: TABLE DATA; Schema: public; Owner: delivery_user
--

COPY public.lab_marker (id, note) FROM stdin;
1	TD03-PERSIST
\.


--
-- Name: items_id_seq; Type: SEQUENCE SET; Schema: public; Owner: delivery_user
--

SELECT pg_catalog.setval('public.items_id_seq', 1, true);


--
-- Name: items items_pkey; Type: CONSTRAINT; Schema: public; Owner: delivery_user
--

ALTER TABLE ONLY public.items
    ADD CONSTRAINT items_pkey PRIMARY KEY (id);


--
-- Name: lab_marker lab_marker_pkey; Type: CONSTRAINT; Schema: public; Owner: delivery_user
--

ALTER TABLE ONLY public.lab_marker
    ADD CONSTRAINT lab_marker_pkey PRIMARY KEY (id);


--
-- PostgreSQL database dump complete
--

\unrestrict dZh3j95ajERbUrVCFYKDs9nQrbISuEgoW8IBx2e0JKc2zgB3NTXc2HQsANXRq9G

