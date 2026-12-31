# Boro's server

The part of [Boro](https://github.com/tanzil7890/boro) that the bots live on.

Boro is a Mac app that lives in the notch. Its bots are AI teammates that keep working when the
chat is closed: each has its own conversation, memory, routines, connected apps and a computer.
This folder is the server behind them. It keeps the bots' state, runs their work, and serves
the pages Boro shows in its Bots window.

It is the `Server` folder of the [`boro`](https://github.com/tanzil7890/boro) repository, so one
clone brings the Mac app and the server:

```bash
git clone https://github.com/tanzil7890/boro.git
```

## How the parts fit

```mermaid
flowchart TB
  subgraph mac["Boro for Mac (Swift, the boro repository)"]
    window["Bots window<br/>shows this server's pages"]
    tasks["Notch, Tasks<br/>hands a task to a bot"]
    peeks["Notch peeks<br/>what a bot did or needs"]
  end

  subgraph server["This folder (TypeScript)"]
    web["Web server<br/>pages, /rpc and /api proxy"]
    api["API<br/>sign-in, bots, runs, bot API"]
    worker["Worker<br/>routines, recovery, sweeps"]
    pg[("PostgreSQL")]
    files[("Files<br/>bot homes, uploads")]
  end

  subgraph outside["Behind provider interfaces"]
    models["Model providers"]
    computers["Bots' computers"]
    apps["Apps and tools"]
  end

  window --> web
  tasks -->|"/api/v1, with a key from the Keychain"| api
  api -->|"/api/v1/alerts"| peeks
  web --> api
  api --> pg
  worker --> pg
  api --> files
  api --> models
  api --> computers
  api --> apps
```

- **Boro starts the server itself.** It runs the server from this folder when Boro starts (once
  your bots are connected), when you open the Bots window, or when you hand a bot a task, and
  stops it when Boro quits. A server on another machine works too: give Boro its `https` address
  in Settings, Bots.
- **The Bots window** is this server's web app inside Boro. Signing in there also connects the
  notch: the server hands Boro an API key, which Boro keeps in the Keychain.
- **The notch** talks to the [bot API](./docs/bot-api.md) under `/api/v1`: it starts tasks, follows
  their events, stops them, and listens on `/api/v1/alerts` for what a bot did or needs.
- **The rest of Boro** (the notch, the character, the shelf, tasks on this Mac) lives beside this
  folder, in `Sources`, and does not need this server. Only the bots do.

## What a bot can do

- Hold one continuing conversation, and keep working in the background.
- Remember what matters between conversations ([memory](./docs/memory.md)).
- Run prompts on a schedule or when something changes ([routines](./docs/routines.md)).
- Use a computer of its own with a browser, a terminal and files ([computer](./docs/computer.md)).
- Read and act in connected apps ([integrations](./docs/integrations.md)), follow written
  know-how ([skills](./docs/skills.md)), and build [pages](./docs/pages.md).
- Work with other bots in one chat ([groups](./docs/groups.md)), within the limits you set
  ([approvals](./docs/approvals.md)).

## Run it

You need Node.js 24.24 or newer in the 24 line (or 26.15.1 or newer), pnpm 12, and PostgreSQL 16
or newer: Docker running, PostgreSQL installed on this machine, or a database of your own.

### Set it up once

From a clone of `boro`:

```bash
cd Server
pnpm install
cp .env.example .env
```

Then open `.env` and change two things. The example file does not start as it is.

1. **Two secrets.** Give `BETTER_AUTH_SECRET` and `ENCRYPTION_KEY` a value each from
   `openssl rand -hex 32`. Do it before the first start: the keys and passwords the server stores
   (a model's key, a connected app) are encrypted with `ENCRYPTION_KEY`, and changing it later
   makes them unreadable.
2. **The database.** The example's `DATABASE_URL` and `DATABASE_MIGRATION_URL` belong to the
   Compose files in `infra`. Nothing answers at that address here, so the start stops with "The
   configured database does not accept a connection". Do one of these:
   - Delete both lines. The server then runs a database of its own: a container when Docker is
     running, otherwise the PostgreSQL installed on this machine.
   - Put the address of your own database in `DATABASE_URL`.

Without Docker, the server takes the first PostgreSQL on your `PATH`, or version 18 or 17 from
Homebrew. An older one fails while the tables are made (`syntax error at or near "NULLS"`): put
version 16 or newer first on your `PATH`.

Every setting is described in [configuration](./docs/self-host-configuration.md).

### Start it

- **With Boro.** Open Boro and choose Bots. Boro starts the server, shows it, and stops it when
  Boro quits. A copy of Boro run with `./dev.sh` finds this folder by itself. The installed Boro
  has to be shown it once: Settings, Bots, **Choose Folder…**.
- **By hand.** `pnpm dev`, then open the address it prints (`http://127.0.0.1:5173` when that
  port is free).

The first start makes the database's tables. The database starts empty: sign up on the page the
server shows.

Then:

- **A model.** Bots need one: Settings, Models ([models](./docs/models.md)).
- **Computers.** They need a set-up of their own: a provider (the example file names `docker`)
  and a computer image, which Boro does not publish yet and which is built from
  `infra/sandboxes/computer` ([computer providers](./docs/self-host-sandbox-providers.md)).
- **Web search and page reading.** On from the start, with no key.
- **Everything else** (email, apps, voice, billing) stays off until you configure it.
  [Setup status](./docs/setup-status.md) lists what is on and what is off.

## What is in here

| Path                                                                    | What it is                                                                                                       |
| ----------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------- |
| `apps/api`                                                              | The HTTP server: sign-in, every procedure a client can call, the bot API, webhooks. It also runs the bots' work. |
| `apps/worker`                                                           | Routines, recovery of interrupted work, and periodic jobs.                                                       |
| `apps/web`                                                              | The web app Boro shows in its Bots window, and the small server that serves it.                                  |
| `packages/contracts`, `core`, `db`, `auth`                              | Shared schemas, product logic, the database and sign-in.                                                         |
| `packages/adapter-kit`, `adapters`                                      | Provider interfaces and their implementations: models, computers, apps, storage, the run engine.                 |
| `packages/memory`, `chat-ui`, `ui-web`, `ui-tokens`, `page-kit`, `i18n` | Memory store and shared interface code.                                                                          |
| `infra`                                                                 | Container images, Compose files and operations scripts.                                                          |
| `docs`                                                                  | Guides. Start with [architecture](./docs/architecture.md).                                                       |

The tree also holds other clients of the same server (`apps/desktop`, `apps/mobile`, `apps/cli`,
`apps/chrome`, `apps/exact`). Boro does not publish them: its client is the Mac app.

## Where things stand

- Boro publishes no container images and runs no hosted service. Run the server from a source
  checkout.
- Boro has no website yet. Addresses in the code that need one use the placeholder domain
  `boro.invalid` and lead nowhere, on purpose ([setup status](./docs/setup-status.md)).

## Checks

```bash
pnpm exec biome check .    # format and lint
pnpm checks                # the repository's own conventions
pnpm test                  # unit tests
```

## Secrets

Never commit `.env` or a real key, password or token: the repository is public. Test values are
plain fakes that no scanner mistakes for a credential, and a hook checks every push
([contributing](./CONTRIBUTING.md#secrets)). To report a vulnerability, see
[SECURITY.md](./SECURITY.md).

## Licence

Apache License 2.0. See [LICENSE](./LICENSE) and [NOTICE](./NOTICE).
