#!/usr/bin/env bash
set -Eeuo pipefail

APP_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
CHECK_ROOT="${DELIVERY_CHECK_ROOT:-$APP_ROOT}"

validate_repo() {
  local root="$1"

  # 1. Shell syntax checks on operational scripts
  bash -n \
    "$root/scripts/deploy.sh" \
    "$root/scripts/rollback.sh" \
    "$root/scripts/regression.sh" \
    "$root/scripts/smoke.sh" \
    "$root/scripts/verify_runtime_contract.sh" || return 1

  # 2. Static policy checks on Dockerfile, compose.yaml, and CI workflow (Python stdlib only)
  python3 - "$root" <<'PY' || return 1
import pathlib
import re
import sys

root = pathlib.Path(sys.argv[1])
errors: list[str] = []

# --- Dockerfile checks ---
dockerfile_path = root / "Dockerfile"
if not dockerfile_path.is_file():
    errors.append("missing Dockerfile")
else:
    df_lines = [
        line.strip()
        for line in dockerfile_path.read_text(encoding="utf-8").splitlines()
        if line.strip() and not line.strip().startswith("#")
    ]
    from_lines = [l for l in df_lines if re.match(r"^FROM\b", l, re.IGNORECASE)]
    if not from_lines:
        errors.append("Dockerfile: no FROM instruction found")
    # Check ARG defaults and FROM image pins
    df_text = dockerfile_path.read_text(encoding="utf-8")
    for match in re.finditer(r"^\s*ARG\s+PYTHON_IMAGE\s*=\s*(\S+)", df_text, re.MULTILINE):
        val = match.group(1).strip("'\"")
        if "@sha256:" not in val:
            errors.append(f"Dockerfile: PYTHON_IMAGE default must be pinned by @sha256: ({val})")
    for fl in from_lines:
        img = fl.split()[1]
        if not img.startswith("${") and "@sha256:" not in img:
            errors.append(f"Dockerfile: FROM image must be pinned by @sha256: ({img})")

    user_lines = [l for l in df_lines if re.match(r"^USER\b", l, re.IGNORECASE)]
    if not user_lines:
        errors.append("Dockerfile: final runtime stage must declare a non-root USER")
    else:
        last_user = user_lines[-1].split(None, 1)[1].strip()
        if re.match(r"^(root|0(:0)?)$", last_user, re.IGNORECASE):
            errors.append(f"Dockerfile: final USER must not be root/0 ({last_user})")

# --- compose.yaml checks ---
compose_path = root / "compose.yaml"
if not compose_path.is_file():
    errors.append("missing compose.yaml")
else:
    c_text = compose_path.read_text(encoding="utf-8")
    forbidden_patterns = [
        (r"(?m)^\s*privileged\s*:\s*true\b", "compose.yaml: privileged: true is forbidden"),
        (r"(?m)^\s*network_mode\s*:\s*[\"']?host[\"']?\b", "compose.yaml: network_mode: host is forbidden"),
        (r"(?m)^\s*pid\s*:\s*[\"']?host[\"']?\b", "compose.yaml: pid: host is forbidden"),
        (r"docker\.sock", "compose.yaml: mounting docker.sock is forbidden"),
        (r"(?m)^\s*build\s*:", "compose.yaml: local build: is forbidden in runtime compose definition"),
        (r"(?m)^\s*POSTGRES_PASSWORD\s*:", "compose.yaml: raw POSTGRES_PASSWORD env var is forbidden (use POSTGRES_PASSWORD_FILE)"),
    ]
    for pat, msg in forbidden_patterns:
        if re.search(pat, c_text):
            errors.append(msg)

    # Parse top-level services blocks cleanly by indentation
    lines = c_text.splitlines()
    in_services = False
    services_indent = None
    svc_name = None
    svc_indent = None
    services: dict[str, str] = {}
    buf: list[str] = []
    for line in lines:
        if not line.strip() or line.lstrip().startswith("#"):
            if svc_name is not None:
                buf.append(line)
            continue
        indent = len(line) - len(line.lstrip(" "))
        stripped = line.strip()
        if not in_services:
            if stripped == "services:":
                in_services = True
                services_indent = indent
            continue
        if indent <= services_indent:
            if svc_name is not None:
                services[svc_name] = "\n".join(buf)
                svc_name = None
                buf = []
            in_services = False
            continue
        if svc_indent is None or indent == svc_indent:
            if svc_name is not None:
                services[svc_name] = "\n".join(buf)
                buf = []
            if stripped.endswith(":"):
                svc_indent = indent
                svc_name = stripped[:-1].strip()
                buf = []
        elif svc_name is not None:
            buf.append(line)
    if svc_name is not None:
        services[svc_name] = "\n".join(buf)

    for required_svc in ("proxy", "delivery-api", "postgres"):
        if required_svc not in services:
            errors.append(f"compose.yaml: missing required service '{required_svc}'")

    for name, block in services.items():
        if not re.search(r"(?m)^\s*read_only\s*:\s*true\b", block):
            errors.append(f"compose.yaml: service '{name}' must set read_only: true")
        if "no-new-privileges:true" not in block:
            errors.append(f"compose.yaml: service '{name}' must set no-new-privileges:true")
        if not re.search(r"(?m)^\s*cap_drop\s*:.*\bALL\b|cap_drop:\s*\n\s*-\s*ALL", block):
            errors.append(f"compose.yaml: service '{name}' must drop ALL capabilities")
        if not re.search(r"(?m)^\s*mem_limit\s*:", block):
            errors.append(f"compose.yaml: service '{name}' must define mem_limit")
        if not re.search(r"(?m)^\s*pids_limit\s*:", block):
            errors.append(f"compose.yaml: service '{name}' must define pids_limit")

        if name in ("delivery-api", "postgres"):
            if re.search(r"(?m)^\s*ports\s*:", block):
                errors.append(f"compose.yaml: service '{name}' must not publish host ports")
        if name == "proxy":
            ports_match = re.findall(r'(?m)^\s*-\s*["\']?([^"\'\n]+)["\']?', block)
            # Filter lines inside ports section
            port_entries = re.findall(r'(?ms)^\s*ports\s*:\s*\n((?:\s*-\s*[^\n]+\n?)+)', block)
            if not port_entries:
                errors.append("compose.yaml: proxy must publish loopback port 127.0.0.1:...")
            else:
                for entry in re.findall(r'^\s*-\s*["\']?([^"\'\n#]+)', port_entries[0], re.MULTILINE):
                    if not entry.strip().startswith("127.0.0.1:"):
                        errors.append(f"compose.yaml: proxy port must bind to 127.0.0.1 only (got: {entry.strip()})")
        if name in ("proxy", "postgres"):
            img_m = re.search(r"(?m)^\s*image\s*:\s*(\S+)", block)
            if not img_m or "@sha256:" not in img_m.group(1):
                errors.append(f"compose.yaml: service '{name}' image must be pinned by @sha256:")

# --- GitHub Actions workflow checks ---
wf_path = root / ".github/workflows/container-delivery.yml"
if not wf_path.is_file():
    errors.append("missing .github/workflows/container-delivery.yml")
else:
    wf_text = wf_path.read_text(encoding="utf-8")
    if re.search(r"(?m)^\s*(?:ssh|scp|rsync|appleboy/ssh-action|webfactory/ssh-agent)\b", wf_text):
        errors.append("workflow: SSH/host deployment commands or actions are forbidden in CI")
    if re.search(r"write-all", wf_text):
        errors.append("workflow: write-all permissions are forbidden")

    # Root permissions check (before 'jobs:')
    pre_jobs = wf_text.split("\njobs:", 1)[0]
    if re.search(r"(?m)^\s*packages\s*:\s*write\b", pre_jobs):
        errors.append("workflow: root permissions must not grant packages: write")

    # Check every uses: line is pinned to a 40-char SHA
    for match in re.finditer(r"(?m)^\s*(?:-\s*)?uses\s*:\s*([^\s#]+)", wf_text):
        ref = match.group(1).strip("'\"")
        if ref.startswith("./"):
            continue
        if not re.search(r"@[a-f0-9]{40}$", ref):
            errors.append(f"workflow: action '{ref}' must be pinned to a 40-char commit SHA")

    # Parse jobs section and ensure only build-publish has packages: write and it is gated off PRs
    if "\njobs:" not in wf_text:
        errors.append("workflow: missing jobs section")
    else:
        jobs_text = wf_text.split("\njobs:", 1)[1]
        job_blocks: dict[str, str] = {}
        cur_job = None
        cur_buf: list[str] = []
        for line in jobs_text.splitlines():
            if not line.strip() or line.lstrip().startswith("#"):
                if cur_job is not None:
                    cur_buf.append(line)
                continue
            indent = len(line) - len(line.lstrip(" "))
            if indent == 0:
                break
            if indent == 2 and line.strip().endswith(":"):
                if cur_job is not None:
                    job_blocks[cur_job] = "\n".join(cur_buf)
                cur_job = line.strip()[:-1]
                cur_buf = []
            elif cur_job is not None:
                cur_buf.append(line)
        if cur_job is not None:
            job_blocks[cur_job] = "\n".join(cur_buf)

        for req_job in ("validate", "build-publish", "supply-chain", "release-candidate"):
            if req_job not in job_blocks:
                errors.append(f"workflow: missing required job '{req_job}'")

        for jname, jblock in job_blocks.items():
            if re.search(r"(?m)^\s*packages\s*:\s*write\b", jblock):
                if jname != "build-publish":
                    errors.append(f"workflow: job '{jname}' must not have packages: write")
                if not re.search(r"github\.event_name\s*!=\s*['\"]pull_request['\"]", jblock) and \
                   not re.search(r"github\.event_name\s*==\s*['\"]push['\"]", jblock):
                    errors.append(f"workflow: publishing job '{jname}' must explicitly exclude pull_request events")

if errors:
    for err in errors:
        print(f"REJECT: {err}", file=sys.stderr)
    raise SystemExit(1)

print("PASS: delivery definitions satisfy Dockerfile, Compose, and workflow safety policies")
PY

  # 3. Compose schema validation (syntax/interpolation check with .env.example)
  if command -v docker >/dev/null 2>&1; then
    docker compose --env-file "$root/.env.example" -f "$root/compose.yaml" -p docker-delivery config --quiet || return 1
  fi
}

run_self_test() {
  local tmpdi
  tmpdir="$(mktemp -d)"
  trap 'rm -rf -- "$tmpdir"' EXIT

  copy_fixture() {
    local dest="$1"
    mkdir -p "$dest/.github/workflows" "$dest/scripts"
    cp "$APP_ROOT/Dockerfile" "$dest/Dockerfile"
    cp "$APP_ROOT/compose.yaml" "$dest/compose.yaml"
    cp "$APP_ROOT/.env.example" "$dest/.env.example"
    cp "$APP_ROOT/.github/workflows/container-delivery.yml" "$dest/.github/workflows/container-delivery.yml"
    cp "$APP_ROOT/scripts/deploy.sh" "$APP_ROOT/scripts/rollback.sh" \
       "$APP_ROOT/scripts/regression.sh" "$APP_ROOT/scripts/smoke.sh" \
       "$APP_ROOT/scripts/verify_runtime_contract.sh" "$dest/scripts/"
  }

  expect_reject() {
    local name="$1"
    local dir="$2"
    if validate_repo "$dir" >/dev/null 2>&1; then
      printf 'FAIL self-test: %s was NOT rejected!\n' "$name" >&2
      exit 1
    fi
    printf 'PASS self-test: %s rejected as expected\n' "$name"
  }

  # Baseline must pass
  validate_repo "$APP_ROOT"

  # Case 1: privileged: true in compose.yaml
  copy_fixture "$tmpdir/case1"
  sed -i 's/read_only: true/privileged: true/' "$tmpdir/case1/compose.yaml"
  expect_reject "privileged-compose" "$tmpdir/case1"

  # Case 2: root packages: write in workflow
  copy_fixture "$tmpdir/case2"
  sed -i 's/contents: read/contents: read\n  packages: write/' "$tmpdir/case2/.github/workflows/container-delivery.yml"
  expect_reject "root-packages-write" "$tmpdir/case2"

  # Case 3: unpinned GitHub Action tag instead of SHA
  copy_fixture "$tmpdir/case3"
  sed -i 's/@3d3c42e5aac5ba805825da76410c181273ba90b1/@v7/' "$tmpdir/case3/.github/workflows/container-delivery.yml"
  expect_reject "unpinned-action-tag" "$tmpdir/case3"

  # Case 4: USER root in Dockerfile
  copy_fixture "$tmpdir/case4"
  sed -i 's/USER 10001:10001/USER root/' "$tmpdir/case4/Dockerfile"
  expect_reject "dockerfile-user-root" "$tmpdir/case4"

  # Case 5: docker.sock mount in compose.yaml
  copy_fixture "$tmpdir/case5"
  sed -i 's|/tmp:/tmp|/var/run/docker.sock:/var/run/docker.sock|; s|./nginx/nginx.conf:/etc/nginx/nginx.conf:ro|/var/run/docker.sock:/var/run/docker.sock:ro|' "$tmpdir/case5/compose.yaml"
  expect_reject "docker-sock-mount" "$tmpdir/case5"

  printf 'PASS: all negative delivery policy self-tests rejected invalid definitions\n'
}

if [[ "${1:-}" == "--self-test" ]]; then
  run_self_test
else
  validate_repo "$CHECK_ROOT"
fi
