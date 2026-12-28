# Dependency Management & Repository Hygiene

This document describes the automated dependency update strategy, Renovate configuration, repository standards, and key external geographical libraries integrated into FamVacay.

---

## Automated Dependency Management (Renovate)

To keep packages up to date and reduce manual maintenance overhead, FamVacay uses **Renovate Bot** (`renovate.json`).

### Configuration Highlights

1. **Noise Reduction & PR Grouping**:
   - Production `minor` and `patch` updates are batched together:
     - Group: `production minor and patch updates`
     - Group Slug: `prod-minor-patch`
   - Linters, type checkers, and test frameworks are grouped:
     - Includes: `eslint*`, `@typescript-eslint/*`, `prettier*`, `vitest*`, `@playwright/*`, `typescript`, `tailwindcss`, `postcss`.
     - Group: `development & quality toolchain`
     - Group Slug: `dev-toolchain`
   - `@playwright/*` and the `mcr.microsoft.com/playwright` image in `.github/workflows/ci.yml` form one group (`playwright`): the image version must equal `@playwright/test`, or every E2E test fails at browser launch. The image rule disables `minimumReleaseAge` because the registry reports no release timestamps, which kept the image out of the group under `internalChecksFilter: "strict"`.
   - Major updates are kept isolated for focused review.
   - `typescript` major updates are suppressed (`allowedVersions: "<7.0.0"`) until upstream ecosystem support matures — see [Known Blocked Major Upgrades](#known-blocked-major-upgrades) below.
   - `postgres` major updates are disabled in Renovate (`matchUpdateTypes: ["major"], enabled: false`) because PostgreSQL major version changes break on-disk volume binary compatibility and require planned manual migration (`pg_dumpall` / `pg_upgrade`).

2. **Security Vulnerability Handling**:
   - Vulnerability and CVE alerts trigger immediate pull requests without rate limits (`schedule: ["at any time"]`).
   - Tagged with `security` and `high-priority` labels.
   - This only works for dependencies Renovate extracts, i.e. the ones in `package.json`. Renovate cannot patch `pnpm-lock.yaml` for indirect dependencies (its locked-dependency update is not implemented for pnpm), so a GitHub alert on a transitive package never gets a Renovate PR. Fix those with an entry under `overrides` in `pnpm-workspace.yaml`, scoped to the vulnerable range, and remove it once the parent depends on a fixed version.
   - Renovate ignores these overrides (`matchDepTypes: ["pnpm-workspace.overrides"]` is disabled): it would otherwise propose a major bump of the override range.

3. **Rate Limits & Schedules**:
   - New pull requests for routine updates are opened every day before 06:00 UTC (`before 6am`); major updates only on Mondays (`before 6am on Monday`).
   - Existing pull requests are rebased at any time (`updateNotScheduled: true`), so they never wait for the next window.
   - Minor and patch updates merge themselves once CI passes (`:automergeMinor`); majors, pins and digest updates are reviewed by hand.
   - Limits: 2 PRs per hour, maximum 5 concurrent open PRs.

4. **Supply Chain Security**:
   - GitHub Actions workflows pin immutable commit SHAs with inline release tag comments (`pinDigests: true`).
   - Container images are pinned by digest in the `Dockerfile`, `docker-compose.yml`, the CI services and the Kubernetes manifests in `k8s/` (the `kubernetes` manager is enabled for that folder). The app's own `famvacay` images are built from source and ignored.
   - Releases must be at least one day old before Renovate proposes them (`minimumReleaseAge: "1 day"`, `internalChecksFilter: "strict"`). This matches pnpm's own `minimumReleaseAge` default: `pnpm install --frozen-lockfile` in CI rejects a lockfile with packages younger than a day (`ERR_PNPM_MINIMUM_RELEASE_AGE_VIOLATION`), so earlier PRs could only fail. Vulnerability fixes are exempt on the Renovate side; if one is younger than a day, add it to `minimumReleaseAgeExclude` in `pnpm-workspace.yaml`.
   - Pull requests automatically rebase when behind the base branch.

---

## External Geographical Datasets & Services

To eliminate hardcoded airport arrays and fixed coordinates, FamVacay integrates open-source packages and geographical data providers. The generated reference datasets and their sources are listed under [Data Sources](../README.md#data-sources).

### 1. `airport-data`
- The OpenFlights airport list (ODbL), pinned as a package. The airports generator takes the city names travellers know from it; the airports themselves come from OurAirports.

### 2. `geolib`
- Performs geodesic distance calculations using the Great-Circle Haversine and Vincenty formulas.
- Used to compute exact straight-line kilometers from user home coordinates to departure airports and between airports.

### 3. `iso-3166-2`, `i18n-iso-countries`, `date-holidays`
- Countries and subdivisions worldwide with localized names, and an offline public-holiday rule set used when the holiday APIs have no data.

### 4. Photon & OpenStreetMap Nominatim Geocoding
- Forward geocoding while typing (departure location, destinations) via [Photon](https://photon.komoot.io) - the public server by default, a self-hosted one via `PHOTON_API_URL` - biased towards the home country chosen in the form. Names come in English, German or French where the public server has them, in the local language otherwise.
- Reverse geocoding for the "My location" button via the public Nominatim server, one request per click. Nominatim is never used for autocomplete: its [usage policy](https://operations.osmfoundation.org/policies/nominatim/) forbids that (see [ADR 0003](adr/0003-geocoding-provider.md)).
- Results are cached for 7 days.

---

## Continuous Integration & Schema Validation

To ensure `renovate.json` syntax and schema remain valid:

- Workflow: `.github/workflows/renovate-validator.yml`
- Runs on every pull request touching Renovate configuration files.
- Command:
  ```bash
  pnpm dlx --package renovate -- renovate-config-validator --strict renovate.json
  ```

---

## Known Blocked Major Upgrades

Majors listed here are held back below Renovate's normal "latest major"
target. Re-attempt one only after confirming the issue below is resolved.

### TypeScript 7

`typescript@7` is the native (Go) compiler and ships no JavaScript compiler
API: the package's main export is only a version stub. Everything that loads
TypeScript as a library breaks, first of all ESLint (`eslint-config-next` ->
`typescript-eslint`, whose peer range is `>=4.8.4 <6.1.0`) and the type-check
step of `next build`. `tsc --noEmit` itself passes on TS 7 since the Prisma 7
upgrade (the earlier `TS7006` implicit-`any` errors on Prisma `include` results
came from Prisma 6's generated types and are gone).

Pinned to `~6.0.3`, the newest release `typescript-eslint` supports. Re-attempt
once `typescript-eslint` and Next.js support TypeScript 7.

### PostgreSQL Major Versions (17, 18)

PostgreSQL Docker images cannot automatically mount or convert data directories initialized
by an older major version (`postgres_data:/var/lib/postgresql/data`). Upgrading from PostgreSQL 16
to 17 or 18 requires a planned maintenance window with a full logical backup (`pg_dumpall`), volume
recreation, and restore (`psql`). Automated major version updates are therefore suppressed in
`renovate.json` (`matchUpdateTypes: ["major"], enabled: false`).

### Prisma 8

Held at `<8.0.0` in `renovate.json`. Prisma 8 replaces the generated client, and
`@auth/prisma-adapter` (2.11.3) still needs the Prisma 7 `PrismaClient`. Prisma 7
gets bug and security fixes until 22 June 2028
([support policy](https://www.prisma.io/docs/orm/versioning-and-support)).
Re-attempt once Auth.js ships an adapter for Prisma 8; mind that Prisma 8 returns
`@db.Date` values as strings and writes a `Date` by the server's local time zone.

### Prisma 7 (done)

Upgraded to Prisma 7 once the end-to-end check this needed was possible: the
client is generated by the `prisma-client` generator into `src/generated/prisma`
(gitignored, run `pnpm exec prisma generate`), connects through the
`@prisma/adapter-pg` driver adapter (`src/lib/db/prisma.ts`), and the CLI reads
`DATABASE_URL` from `prisma.config.ts`. `prisma migrate dev` no longer seeds or
generates on its own: run `pnpm run db:seed` / `prisma generate` explicitly.
Verified against a scratch Postgres 16: `migrate deploy` from an empty database
(CLI and the Docker `migrator` image), `db seed`, and real reads/writes through
the standalone build and the Docker `runner` image.

---

## Repository Hygiene Baseline

FamVacay enforces strict cross-platform code formatting and normalization standards:

### 1. `.editorconfig`
- Universal UTF-8 character encoding.
- LF line endings across Unix and Windows environments.
- 2-space indentation with trailing whitespace trimming.
- Exceptions: Batch and PowerShell scripts preserve CRLF for Windows compatibility.

### 2. `.gitattributes`
- `* text=auto eol=lf`: Normalizes line endings to LF upon checkout and commit.
- Binary flags explicitly configured for media formats (`.png`, `.jpg`, `.ico`, `.woff2`).
