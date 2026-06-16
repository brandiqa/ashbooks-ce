# ASHBOOKS LOG

## Log - 4th June 2026

### Development Sandbox 

  Ashbooks is an accounting web app that I am building using Sveltekit and Deno. My development environment includes:
  
  - Zorin OS 17. 3
  - zsh 5.8.1 shell terminal
  - bubblewrap 0.11.2
  - deno 2.8.0 (installed at `~/.deno/bin/deno`)
  - starship 1.25.1 (installed at `/usr/local/bin/starship`)
  - Zed 1.5.3 
  
  My current project path is `/home/mike/projects/ashbooks` which is currently has the following strcuture:

  ```bash
  ashbooks
  └── sandbox
      ├── shell.sh
      └── starship.toml
```
  
  I haven't bootstrapped the svelte project yet as I would like to setup a dev sandbox first that protects my machine from malicious packages infected through supply chain. I need to create a bash script that uses the latest version of bubblewrap to create a secure development sandbox.
  
  Here are the requirements:

  - Ensure the sandbox script does not contain my personal user name i.e. `/home/mike` since the project will be accessed by future contributors. Use `${HOME}` instead.
  - The sandbox script (`shell.sh`) will only support Linux platforms with zsh shell. Windows users will require WSL. Mac not supported.
  - The sandbox script will need to check the following prerequisites before continuing:
    - zsh 5.8.1 or greater
    - bubblewrap 0.11.2 or greater
    - deno 2.8 or greater (use `~/.deno/bin/deno`)
    - starship 1.25 (optional, use `/usr/local/bin/starship`)
  - The script needs to export PROJECT_NAME = "AshBooks" which will be passed on to starship custom configuration
  - The sandbox environment should block access to the filesystem except where permissions are given
  - The sandbox home (`/home/user`) should be assigned to the environment variable `${SANDBOX_HOME}` and be bound to `~/.bwrap/home/` so as to allow persistent writes separate from the host. 
  - The sandbox environment should provide a seperate deno cache folder from the host and should be bound to `~/.bwrap/home/.cache/deno`. The deno 2.8 binary should be mounted on `${SANDBOX_HOME}.deno/bin/deno`. This deno cache folder will be shared with other future sandboxed projects.
  - Host Directory Preparation: Ensure the persistent host directories exist (`~/.bwrap/home/ `and `~/.bwrap/home/.cache/deno`).
  - The sandbox environment should have internet access in order to allow deno install commands to run
  - The sandbox script should generate a default `.zshrc`on the first run and be placed in `${SANDBOX_HOME}`. The local file `~/zsh_aliases` should also be mounted on `${SANDBOX_HOME}`. Ensure the newly generated `.zshrc` links to this file.
  - The sandbox environment should have its own `.zsh_history` located in `${SANDBOX_HOME}`.
  - Place all binding commands that could fail because of a missing file like `~/zsh_aliases` in a function that checks for existence before mounting.
  - I would like if `${SANDBOX_HOME}` can be shared with other Deno projects in the future so as to re-use the same configuration and cached packages.
  - Lockfile Implementation: The sandbox script will need to use flock (file lock) to prevent a second instance from running. The script will attempt to grab an exclusive lock on a file (e.g., `sandbox/shell.lock`). If another instance holds it, the script will abort with an error message. (The file `sandbox/shell.lock` needs to be created if missing)
  - The sandbox environment will need a simple custom PS1 with colour showing [ashbooks-sandbox] ~/path $ so you always know you're inside the sandbox
  - The sandbox environment will need to add `eval "$(starship init zsh)"` to the new `.zshrc`. We need to mount `~/.config/starship.toml` onto `${SANDBOX_HOME}/.config/starship.toml` and configure it with a custom label showing that we are inside [ashbooks-sandbox] sandbox. This step should only be done if the `starship` binary has been installed.
  
  Do note I haven't included the SSH folder in the sandbox. My plan is to perform ssh operations outside the sandbox. This way maliciuos scripts cannnot access my .ssh keys. The following function has been added to  ~/.zshrc to prevent running js/ts utility commands outside the sandbox.


```zsh
# Complete host-side guardrails for JS/TS ecosystems 
function node deno bun npx bunx npm pnpm pnpx yarn yarnpkg corepack {
    print -P "\n%F{red}✕ Error: Execution of '$0' is blocked on the host.%f"
    print -P "%F{yellow}➔ Please run this command inside your project sandbox.%f\n"
    return 1
}
```

I've provided `.bashrc` configuration just incase a rogue script accesses the bash shell:

```bash
# Complete host-side guardrails for JS/TS ecosystems
_block_host_cmd() {
    printf "\033[0;31mError: Execution of '%s' is blocked on the host.\033[0m\n" "$1"
    printf "Please run this command inside your project sandbox.\n"
    return 1
}

# Node / JS Runtimes & Executors
node() { _block_host_cmd "node"; }
deno() { _block_host_cmd "deno"; }
bun() { _block_host_cmd "bun"; }
npx() { _block_host_cmd "npx"; }
bunx() { _block_host_cmd "bunx"; }

# Package Managers & Version Tools
npm() { _block_host_cmd "npm"; }
pnpm() { _block_host_cmd "pnpm"; }
pnpx() { _block_host_cmd "pnpx"; }
yarn() { _block_host_cmd "yarn"; }
yarnpkg() { _block_host_cmd "yarnpkg"; }
corepack() { _block_host_cmd "corepack"; }
```

Here are several more requirements/recommednations

- We need to dynamically generate configuration files on the host before mounting them into the sandbox so the environment feels native upon entry.
- Dynamic .zshrc Generation: * Check if `~/.bwrap/home/.zshrc` exists. If not, generate it.
- Alias Linking: Add a line to this `.zshrc `to source `~/.zsh_aliases `(if it exists).
- History Configuration: Set HISTFILE=/home/user/.zsh_history to keep history isolated.
- Conditional Mounting Logic: Create a bash function (e.g., bind_if_exists) that takes a host path and a sandbox path. It will check [ -f "$host_path" ] or [ -d "$host_path" ] and append the appropriate --bind or --ro-bind arguments to an array, preventing bwrap from crashing due to missing files.

- Core bwrap Execution Strategy: bubblewrap is secure by default, meaning we have to explicitly poke holes for the things we need. 
  - To get zsh and standard tools working, we must mount the host's system directories as read-only: /usr, /lib, /lib64, /bin, /sbin
  - /etc/resolv.conf (crucial for internet access)
  - Standard API filesystems: --proc /proc, --dev /dev
  - Networking: Use --share-net to allow Deno to download packages.
  - Project Folder: Bind your current directory (/home/mike/projects/ashbooks) to a working directory inside the sandbox (e.g., /workspace).
  - The Shared Sandbox Home: Bind ~/.bwrap/home/ to /home/user.
  - The Deno Binary: Read-only bind /home/mike/.deno/bin/deno to /home/user/.deno/bin/deno.

## Log - 5th June 2026

Executed the deno sveltkit install command:

```sh
deno run -A npm:sv create .

HINT: Run "sv --help" to get the full list of commands, add-ons, and examples to one-shot and skip interactive prompts.
┌  Welcome to the Svelte CLI! (v0.15.4)
│
◇  Directory not empty. Continue?
│  Yes
│
◇  Which template would you like?
│  SvelteKit minimal
│
◇  Add type checking with TypeScript?
│  Yes, using TypeScript syntax
│
◇  What would you like to add to your project? (use arrow keys / space bar)
│  prettier, eslint, vitest, playwright, tailwindcss, sveltekit-adapter, drizzle, better-auth
│
◇  vitest: What do you want to use vitest for?
│  unit testing, component testing
│
◇  tailwindcss: Which plugins would you like to add?
│  typography, forms
│
◇  drizzle: Which database would you like to use?
│  SQLite
│
◇  drizzle: Which SQLite client would you like to use?
│  libSQL
│
◇  sveltekit-adapter: Which SvelteKit adapter would you like to use?
│  auto
│
│
◆  Successfully installed dependencies with deno
│
◇  Successfully formatted modified files
│
◇  What's next? ────────────────────────────────────────────────────────────────╮
│                                                                               │
│  📁 Project steps                                                             │
│                                                                               │
│    1: deno task dev --open                                                    │
│                                                                               │
│  To close the dev server, hit Ctrl-C                                          │
│                                                                               │
│  🧩 Add-on steps                                                              │
│                                                                               │
│    playwright:                                                                │
│      - Run npx playwright install to download browsers                        │
│      - Visit /demo/playwright to see the demo page                            │
│      - Run npm run test:e2e to execute the example tests                      │
│    drizzle:                                                                   │
│      - Check DATABASE_URL in .env and adjust it to your needs                 │
│      - Run deno task db:push to update your database schema                   │
│    better-auth:                                                               │
│      - Run deno task auth:schema to generate the auth schema                  │
│      - Run deno task db:push to update your database                          │
│      - Check ORIGIN & BETTER_AUTH_SECRET in .env and adjust it to your needs  │
│      - Visit /demo/better-auth route to view the demo                         │
│                                                                               │
│  Stuck? Visit us at https://svelte.dev/chat                                   │
│                                                                               │
├───────────────────────────────────────────────────────────────────────────────╯
│
└  You're all set!

```
