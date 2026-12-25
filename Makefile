COMPOSE_FILE := docker/docker-compose.yml
BACKUP_DIR := docker/backup
CONFLUENCE_DATA_VOLUME := docker_confluence-data
POSTGRES_DATA_VOLUME := confluencecli_postgres-data
CONFLUENCE_E2E_PROFILE ?= local-dc
CONFLUENCE_E2E_SPACE ?= TEST

.PHONY: build test test-e2e test-cloud-canary test-cloud-lifecycle fmt lint msrv coverage check nix-check pypi-install-smoke ci-tools release-check release-patch release-minor release-major confluence-start confluence-stop confluence-wait confluence-logs confluence-reset confluence-backup confluence-restore

build:
	cargo build --locked

test:
	cargo test --locked --all-targets

# Run end-to-end tests against a real Confluence instance.
# Defaults to the local Data Center profile created during local setup.
# Optional overrides:
#   CONFLUENCE_E2E_PROFILE
#   CONFLUENCE_E2E_SPACE
#   CONFLUENCE_E2E_BASE_URL / CONFLUENCE_E2E_TOKEN / CONFLUENCE_E2E_PROVIDER / CONFLUENCE_E2E_API_PATH
#   CONFLUENCE_E2E_TOKEN_KIND / CONFLUENCE_E2E_CLOUD_ID (for scoped Cloud tokens)
# Set CONFLUENCE_E2E_PROFILE= to force env-driven mode instead of profile mode.
test-e2e:
	cargo build --locked
	CONFLUENCE_CLI_BIN=$(CURDIR)/target/debug/confluence CONFLUENCE_E2E_PROFILE=$(CONFLUENCE_E2E_PROFILE) CONFLUENCE_E2E_SPACE=$(CONFLUENCE_E2E_SPACE) cargo nextest run --test e2e --run-ignored all

# The Confluence Cloud suites cloud-e2e.yml runs. They need the
# CONFLUENCE_E2E_* settings of the confluence-cloud-e2e environment.
test-cloud-canary:
	cargo test --locked --test e2e e2e_cli_canary -- --ignored --exact

test-cloud-lifecycle:
	cargo test --locked --test e2e e2e_cli_lifecycle -- --ignored --exact

fmt:
	cargo fmt --all

lint:
	cargo fmt -- --check
	cargo clippy --locked --all-targets -- -D warnings

# The rust-version Cargo.toml declares, checked with that exact toolchain.
MSRV := $(shell sed -n 's/^rust-version *= *"\(.*\)"/\1/p' Cargo.toml)

msrv:
	cargo +$(MSRV) check --locked --all-targets

# Coverage report (cobertura.xml) for Codecov. Requires cargo-tarpaulin.
coverage:
	cargo tarpaulin --out xml

check: lint test

# Build the flake package (including its test suite) for the current system.
nix-check:
	nix flake check --print-build-logs

release-check:
	cargo fmt --all --check
	cargo clippy --locked --all-targets -- -D warnings
	cargo test --locked --all-targets
	cargo run --locked -- >/dev/null
	cargo run --locked -- --help >/dev/null
	cargo run --locked -- page create --help >/dev/null
	cargo run --locked -- schema --command 'page get' >/dev/null
	cargo package --locked
	install_dir="$$(mktemp -d)"; trap 'rm -rf "$$install_dir"' EXIT; cargo install --locked --path . --root "$$install_dir"; "$$install_dir/bin/confluence" --version

release-patch:
	vership bump patch

release-minor:
	vership bump minor

release-major:
	vership bump major

# ── Local Confluence (Data Center) for integration testing ───────────────────
confluence-start:
	docker compose -f $(COMPOSE_FILE) up -d

confluence-stop:
	docker compose -f $(COMPOSE_FILE) down

confluence-wait:
	docker/wait-for-confluence.sh

confluence-logs:
	docker compose -f $(COMPOSE_FILE) logs -f confluence

confluence-reset:
	docker compose -f $(COMPOSE_FILE) down -v
	docker volume rm -f $(CONFLUENCE_DATA_VOLUME) $(POSTGRES_DATA_VOLUME) >/dev/null 2>&1 || true

confluence-backup:
	docker compose -f $(COMPOSE_FILE) stop
	mkdir -p $(BACKUP_DIR)
	docker run --rm -v $(CONFLUENCE_DATA_VOLUME):/data -v $(CURDIR)/$(BACKUP_DIR):/backup busybox tar czf /backup/confluence-data.tar.gz -C /data .
	docker run --rm -v $(POSTGRES_DATA_VOLUME):/data -v $(CURDIR)/$(BACKUP_DIR):/backup busybox tar czf /backup/postgres-data.tar.gz -C /data .
	docker compose -f $(COMPOSE_FILE) start
	@echo "Backup written to $(BACKUP_DIR)/ (confluence-data.tar.gz, postgres-data.tar.gz)"

confluence-restore:
	test -f $(BACKUP_DIR)/confluence-data.tar.gz
	test -f $(BACKUP_DIR)/postgres-data.tar.gz
	docker compose -f $(COMPOSE_FILE) down -v
	docker volume rm -f $(CONFLUENCE_DATA_VOLUME) $(POSTGRES_DATA_VOLUME) >/dev/null 2>&1 || true
	docker volume create $(CONFLUENCE_DATA_VOLUME)
	docker volume create $(POSTGRES_DATA_VOLUME)
	docker run --rm -v $(CONFLUENCE_DATA_VOLUME):/data -v $(CURDIR)/$(BACKUP_DIR):/backup busybox tar xzf /backup/confluence-data.tar.gz -C /data
	docker run --rm -v $(POSTGRES_DATA_VOLUME):/data -v $(CURDIR)/$(BACKUP_DIR):/backup busybox tar xzf /backup/postgres-data.tar.gz -C /data
	docker compose -f $(COMPOSE_FILE) up -d
	@echo "Restore complete - run 'make confluence-wait' to confirm readiness (first boot may take several minutes)"

# Install the published PyPI package with uv into a throwaway root and run it.
pypi-install-smoke:
	@set -e; \
	install_root=$$(mktemp -d); \
	UV_TOOL_DIR="$$install_root/tools" UV_TOOL_BIN_DIR="$$install_root/bin" \
		uv tool install --force confluence-cli-rs; \
	"$$install_root/bin/confluence" --version; \
	"$$install_root/bin/confluence" schema --command 'page get' >/dev/null

# Runner setup for the dependency-update job: the pinned toolchain from
# rust-toolchain.toml and the cargo-nextest version .mise.toml pins.
ci-tools:
	rustup toolchain install
	cargo install cargo-nextest --version 0.9.143 --locked
