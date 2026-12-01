# TD05 - Vulnerability Triage

## 1. Scan summary

- **Image**: `ghcr.io/antoninesilv/containerization/delivery-api@sha256:551f77f7c1fcb94da5f7d382eb9b636cfb1a686bb4e344bfb4b6e8c3f7dc1e03`
- **Scanner**: `aquasec/trivy:0.73.0@sha256:4bbf3824d974b70f27631005e2e6194d4d8fbd6e72c4a9e04cf521e25c5cb07f` (offline `.tar` scan, no Docker socket, `2026-12-01T10:32:39Z`)
- **Inventory**: Debian `13.7` (87 OS packages) + 13 PyPI packages (`101` components in `sbom.cdx.json`)
- **Checksums (`scanner-artifacts.sha256`)**:
  - `sbom.cdx.json`: `8d320cbfacde9651a781c91380f6ab2c49b4dcff66234c641e848c9609378851`
  - `vulnerabilities.json`: `1fd70787a3c99a724062bd7e0fba15096d700b79a911288adf7c2ee36dad1a1e`
- **Raw counts**: `0 CRITICAL`, `61 HIGH` (18 unique CVEs, all Debian OS), `143 MEDIUM`, `94 LOW`, `14 UNKNOWN`.
  Notably, all 13 Python packages (`Flask 3.1.2`, `Werkzeug 3.1.8`, `gunicorn 23.0.0`, `psycopg 3.2.9`, `Jinja2 3.1.6`, etc.) had **0 `CRITICAL` and 0 `HIGH` CVEs**.

## 2. Triage of the 18 unique `HIGH` CVEs

### Fixable Debian CVEs (5 unique CVEs -> Rebuild planned in TD06)

Because TD05 keeps the exact TD02 digest while adding runtime hardening, these 5 are accepted short-term until **`2026-12-15`** (`antonin.charron`) and scheduled for a base-image rebuild + re-scan in TD06:

| CVE | Package (installed -> fixed) | Reachability in `delivery-api` | Decision & residual risk |
| :--- | :--- | :--- | :--- |
| **CVE-2026-85091** | `zlib1g` (`1:1.3.dfsg+really1.3.1-1+b1` -> `...deb13u1`) | Low/indirect: API only accepts JSON (`MAX_CONTENT_LENGTH=16KB`) and never decompresses user gzip streams | Rebuild in TD06 (due `2026-12-15`). Non-root + `read_only` + `cap_drop: ALL` mitigate in the meantime |
| **CVE-2026-84782** | `libssl3t64`, `openssl` (`3.5.7-1~deb13u2` -> `...deb13u3`) | Not reachable: DTLS (UDP) handshake issue, API only serves HTTP/TCP behind Nginx | Rebuild in TD06 (due `2026-12-15`). No UDP/DTLS socket open |
| **CVE-2026-103111** | `libpcre2-8-0` (`10.46-1~deb13u2` -> `...deb13u3`) | Not reachable: Python uses its own `re` engine, not PCRE2 | Rebuild in TD06 (due `2026-12-15`) |
| **CVE-2026-124851** | `libzstd1` (`1.5.7+dfsg-1` -> `...deb13u1`) | Not reachable: no zstd compression used anywhere in the stack | Rebuild in TD06 (due `2026-12-15`) |
| **CVE-2026-109518** | `apt`, `libapt-pkg7.0` (`3.0.3` -> `3.0.4`) | Not reachable at runtime: `apt` is never run (`USER 10001`, `read_only: true`) | Rebuild in TD06 (due `2026-12-15`); distroless would remove `apt` altogether |

### Unpatched Debian CVEs (`NO_FIX`, 13 unique CVEs -> Mitigated + time-bounded accept)

Accepted until **`2026-12-31`** (`antonin.charron`) because none of the affected code paths are exposed or reachable under TD05 controls:

| CVEs | Package(s) | Why it's not reachable / mitigated |
| :--- | :--- | :--- |
| **CVE-2026-76642, 78408, 78409, 78410** (4) | `util-linux`, `mount`, `login`, `bsdutils`, `libmount1`, etc. (`2.41.5-0+deb13u1`) | Needs `CAP_SYS_ADMIN` or privileged shell; blocked by `cap_drop: [ALL]`, `no-new-privileges:true`, UID `10001`, `read_only: true` |
| **CVE-2026-119373, 119374, 119379** (3) | `libsqlite3-0` (`3.46.1-7+deb13u2`) | App uses PostgreSQL (`psycopg 3.2.9`), never SQLite |
| **CVE-2026-107494, 124709** (2) | `libssl3t64`, `openssl` (`3.5.7-1~deb13u2`) | QUIC (UDP/HTTP3) only; API serves HTTP/1.1 TCP behind Nginx with `256m` `mem_limit` |
| **CVE-2026-16742** | `libsystemd0`, `libudev1` (`257.13-1~deb13u1`) | `systemd-homed` is not running (PID 1 is `gunicorn`) |
| **CVE-2026-54369** | `libacl1` (`2.3.2-2+b1`) | API does no POSIX ACL operations; filesystem is `read_only: true` |
| **CVE-2025-69720** | `libncursesw6`, `libtinfo6`, `ncurses-*` (`6.5+20250216-2`) | Terminal UI library, unused by Flask/Gunicorn |
| **CVE-2026-9538** | `perl-base` (`5.40.1-6+deb13u1`) | `perl-Archive-Tar` is never invoked by the Python app |

## 3. Re-evaluation trigger

Any change to `Dockerfile` or `requirements.txt`, or passing `2026-12-15` (fixable) / `2026-12-31` (`NO_FIX`), invalidates this triage and requires a fresh Trivy scan on the new digest.
