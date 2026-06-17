#!/usr/bin/env -S deno run --allow-run --allow-read --allow-env
// =============================================================================
// scripts/commit.ts — Interactive conventional commit prompt for Ashbooks CE
// Usage: deno task commit
// =============================================================================

import * as path from 'jsr:@std/path';

// =============================================================================
// TYPES
// =============================================================================

interface CommitType {
	value: string;
	description: string;
}

interface CommitAnswers {
	type: string;
	scope: string;
	isBreaking: boolean;
	breakingDescription: string;
	subject: string;
	body: string;
	issues: string;
}

// =============================================================================
// CONSTANTS
// =============================================================================

const COMMIT_TYPES: CommitType[] = [
	{ value: 'chore', description: "Other changes that don't modify src or test files" },
	{ value: 'feat', description: 'A new feature' },
	{ value: 'fix', description: 'A bug fix' },
	{ value: 'docs', description: 'Documentation only changes' },
	{ value: 'style', description: 'Formatting, missing semicolons, etc — no logic change' },
	{ value: 'refactor', description: 'A code change that neither fixes a bug nor adds a feature' },
	{ value: 'perf', description: 'A code change that improves performance' },
	{ value: 'test', description: 'Adding or correcting tests' },
	{ value: 'build', description: 'Changes that affect the build system or dependencies' },
	{ value: 'ci', description: 'Changes to CI configuration files and scripts' }
];

const PREDEFINED_SCOPES: string[] = [
	'db',
	'ui',
	'sandbox',
	'config',
	'routes',
	'schema',
	'auth',
	'docker',
	'scripts',
	'tests'
];

const SUBJECT_MAX_LENGTH = 72;
const SUBJECT_MIN_LENGTH = 10;
const PROTECTED_BRANCHES = ['main', 'master', 'production'];

// =============================================================================
// TERMINAL UTILITIES
// =============================================================================

const c = {
	reset: '\x1b[0m',
	bold: '\x1b[1m',
	dim: '\x1b[2m',
	red: '\x1b[31m',
	green: '\x1b[32m',
	yellow: '\x1b[33m',
	blue: '\x1b[34m',
	cyan: '\x1b[36m',
	white: '\x1b[37m'
};

function print(msg: string) {
	Deno.stdout.writeSync(new TextEncoder().encode(msg));
}
function println(msg = '') {
	print(msg + '\n');
}
function error(msg: string) {
	println(`${c.red}✕ ${msg}${c.reset}`);
}
function warn(msg: string) {
	println(`${c.yellow}⚠ ${msg}${c.reset}`);
}
function success(msg: string) {
	println(`${c.green}✔ ${msg}${c.reset}`);
}
function info(msg: string) {
	println(`${c.cyan}ℹ ${msg}${c.reset}`);
}
function label(msg: string) {
	println(`\n${c.bold}${c.blue}${msg}${c.reset}`);
}
function divider() {
	println(`${c.dim}${'─'.repeat(60)}${c.reset}`);
}

// =============================================================================
// INPUT UTILITIES
// =============================================================================

async function prompt(question: string, defaultValue = ''): Promise<string> {
	const hint = defaultValue ? ` ${c.dim}(${defaultValue})${c.reset}` : '';
	print(`${c.white}${question}${hint}${c.reset} `);
	const buf = new Uint8Array(1024);
	const n = await Deno.stdin.read(buf);
	const input = new TextDecoder().decode(buf.subarray(0, n ?? 0)).trim();
	return input || defaultValue;
}

async function promptMultiline(question: string, maxLineLength = 100): Promise<string> {
	println(`${c.white}${question}${c.reset}`);
	println(
		`${c.dim}Enter one line at a time. Leave a line empty and press Enter to finish.${c.reset}`
	);

	const lines: string[] = [];
	while (true) {
		print(`${c.dim}>${c.reset} `);
		const buf = new Uint8Array(1024);
		const n = await Deno.stdin.read(buf);
		const line = new TextDecoder().decode(buf.subarray(0, n ?? 0)).trim();

		// Empty line signals end of input
		if (!line) {
			if (lines.length === 0) return ''; // skipped entirely
			break;
		}

		// Validate line length
		if (line.length > maxLineLength) {
			error(`Line too long — ${line.length} chars, max ${maxLineLength}. Please re-enter.`);
			continue;
		}

		lines.push(line);
		println(`${c.dim}  ${lines.length} line(s) entered. Empty line to finish.${c.reset}`);
	}

	return lines.join('\n');
}

async function confirm(question: string, defaultYes = false): Promise<boolean> {
	const hint = defaultYes ? 'Y/n' : 'y/N';
	print(`${c.white}${question}${c.reset} ${c.dim}[${hint}]${c.reset} `);
	const buf = new Uint8Array(8);
	const n = await Deno.stdin.read(buf);
	const input = new TextDecoder()
		.decode(buf.subarray(0, n ?? 0))
		.trim()
		.toLowerCase();
	if (!input) return defaultYes;
	return input === 'y' || input === 'yes';
}

async function select(question: string, options: string[]): Promise<string> {
	println(`\n${c.white}${question}${c.reset}`);
	options.forEach((opt, i) => {
		println(`  ${c.cyan}${String(i + 1).padStart(2)}.${c.reset} ${opt}`);
	});
	while (true) {
		print(`\n${c.white}Enter number:${c.reset} `);
		const buf = new Uint8Array(8);
		const n = await Deno.stdin.read(buf);
		const input = new TextDecoder().decode(buf.subarray(0, n ?? 0)).trim();
		const index = parseInt(input, 10) - 1;
		if (!isNaN(index) && index >= 0 && index < options.length) {
			return options[index];
		}
		error(`Please enter a number between 1 and ${options.length}`);
	}
}

// =============================================================================
// GIT UTILITIES
// =============================================================================

async function run(cmd: string[]): Promise<{ stdout: string; stderr: string; code: number }> {
	const proc = new Deno.Command(cmd[0], {
		args: cmd.slice(1),
		stdout: 'piped',
		stderr: 'piped'
	});
	const { code, stdout, stderr } = await proc.output();
	return {
		code,
		stdout: new TextDecoder().decode(stdout).trim(),
		stderr: new TextDecoder().decode(stderr).trim()
	};
}

async function getStagedFiles(): Promise<string[]> {
	const { stdout } = await run(['git', 'diff', '--staged', '--name-only']);
	return stdout ? stdout.split('\n').filter(Boolean) : [];
}

async function getCurrentBranch(): Promise<string> {
	const { stdout } = await run(['git', 'rev-parse', '--abbrev-ref', 'HEAD']);
	return stdout;
}

async function getLastCommits(n = 5): Promise<string[]> {
	const { stdout } = await run(['git', 'log', `--oneline`, `-${n}`]);
	return stdout ? stdout.split('\n').filter(Boolean) : [];
}

async function hasUnstagedChanges(): Promise<boolean> {
	const { stdout } = await run(['git', 'diff', '--name-only']);
	return stdout.length > 0;
}

// =============================================================================
// SCOPE INFERENCE
// Infers likely scopes from staged file paths and merges with predefined list
// =============================================================================

function inferScopesFromFiles(files: string[]): string[] {
	const inferred = new Set<string>();

	for (const file of files) {
		const parts = file.split('/');

		// src/routes/... → routes
		// src/lib/server/db/... → db
		// src/lib/... → lib subfolder name
		// sandbox/... → sandbox
		// scripts/... → scripts
		// drizzle/... → schema
		// .husky, .github, etc → ci
		// docker* → docker
		// *.config.* → config

		if (parts[0] === 'src') {
			if (parts[1] === 'routes') inferred.add('routes');
			else if (parts[1] === 'lib') {
				if (parts[2] === 'server') {
					if (parts[3] === 'db') inferred.add('db');
					else inferred.add('server');
				} else inferred.add('ui');
			}
		} else if (parts[0] === 'sandbox') inferred.add('sandbox');
		else if (parts[0] === 'scripts') inferred.add('scripts');
		else if (parts[0] === 'drizzle') inferred.add('schema');
		else if (parts[0].startsWith('.gh')) inferred.add('ci');
		else if (parts[0].toLowerCase().includes('docker')) inferred.add('docker');
		else if (file.includes('.config.')) inferred.add('config');
		else if (file.includes('test') || file.includes('spec')) inferred.add('tests');
	}

	// Merge inferred first (most relevant), then predefined not already present
	const merged = [...inferred];
	for (const s of PREDEFINED_SCOPES) {
		if (!merged.includes(s)) merged.push(s);
	}
	merged.push('none');
	return merged;
}

// =============================================================================
// SUBJECT VALIDATION
// =============================================================================

function validateSubject(subject: string): string | null {
	if (!subject) return 'Subject cannot be empty';
	if (subject.length < SUBJECT_MIN_LENGTH)
		return `Subject too short (min ${SUBJECT_MIN_LENGTH} chars)`;
	if (subject.length > SUBJECT_MAX_LENGTH)
		return `Subject too long — ${subject.length} chars, max ${SUBJECT_MAX_LENGTH}`;
	if (/^[A-Z]/.test(subject)) return 'Subject must start with a lowercase letter';
	if (/\.$/.test(subject)) return 'Subject must not end with a period';
	return null;
}

// =============================================================================
// BUILD COMMIT MESSAGE
// =============================================================================

function buildCommitMessage(answers: CommitAnswers): string {
	const scope = answers.scope && answers.scope !== 'none' ? `(${answers.scope})` : '';
	const breaking = answers.isBreaking ? '!' : '';
	const header = `${answers.type}${scope}${breaking}: ${answers.subject}`;

	const sections: string[] = [header];

	if (answers.body) {
		sections.push(answers.body);
	}

	const footers: string[] = [];

	if (answers.isBreaking && answers.breakingDescription) {
		footers.push(`BREAKING CHANGE: ${answers.breakingDescription}`);
	}

	if (answers.issues) {
		const refs = answers.issues
			.split(',')
			.map((i) => i.trim())
			.filter(Boolean)
			.map((i) => (i.startsWith('#') ? `Closes ${i}` : `Closes #${i}`));
		footers.push(...refs);
	}

	if (footers.length) sections.push(footers.join('\n'));

	return sections.join('\n\n');
}

// =============================================================================
// MAIN
// =============================================================================

async function main() {
	println(`\n${c.bold}${c.cyan}╔══════════════════════════════════════╗`);
	println(`║     Ashbooks CE — Commit Helper      ║`);
	println(`╚══════════════════════════════════════╝${c.reset}`);

	// --- 1. Check staged files ---
	const staged = await getStagedFiles();
	if (staged.length === 0) {
		error("No staged files found. Run 'git add <files>' before committing.");
		Deno.exit(1);
	}

	info(`${staged.length} staged file(s):`);
	staged.forEach((f) => println(`  ${c.dim}• ${f}${c.reset}`));

	// --- 2. Warn if unstaged changes also exist ---
	if (await hasUnstagedChanges()) {
		warn('You have unstaged changes that will NOT be included in this commit.');
	}

	// --- 3. Warn if on a protected branch ---
	const branch = await getCurrentBranch();
	if (PROTECTED_BRANCHES.includes(branch)) {
		warn(`You are committing directly to '${branch}'.`);
		const proceed = await confirm('Continue anyway?', false);
		if (!proceed) {
			info('Commit aborted. Consider creating a feature branch.');
			Deno.exit(0);
		}
	}

	// --- 4. Show recent commits for context ---
	const lastCommits = await getLastCommits(3);
	if (lastCommits.length) {
		label('Recent commits:');
		lastCommits.forEach((c) => println(`  ${c}`));
	}

	divider();

	// --- 5. Select commit type ---
	label('Step 1 of 6 — Commit type');
	const typeOptions = COMMIT_TYPES.map(
		(t) => `${t.value.padEnd(10)} ${c.dim}${t.description}${c.reset}`
	);
	const typeSelection = await select('What type of change is this?', typeOptions);
	const selectedType = COMMIT_TYPES[typeOptions.indexOf(typeSelection)].value;

	// --- 6. Select scope ---
	label('Step 2 of 6 — Scope');
	info('Suggested scopes based on staged files + predefined list:');
	const scopeOptions = inferScopesFromFiles(staged);
	const scopeSelection = await select('What is the scope of this change?', scopeOptions);
	const selectedScope = scopeSelection === 'none' ? '' : scopeSelection;

	// --- 7. Breaking change ---
	label('Step 3 of 6 — Breaking change');
	info(
		'A breaking change means existing users must update their setup (e.g. DB migration required, env var renamed, route removed).'
	);
	const isBreaking = await confirm('Is this a breaking change?', false);
	let breakingDescription = '';
	if (isBreaking) {
		// breakingDescription = await prompt('Describe what breaks and how to migrate:');
		breakingDescription = await promptMultiline('Describe what breaks and how to migrate:');
	}

	// --- 8. Subject ---
	label('Step 4 of 6 — Subject');
	info(
		`Short summary of the change. Max ${SUBJECT_MAX_LENGTH} chars, lowercase, no trailing period.`
	);

	let subject = '';
	while (true) {
		subject = await prompt('Subject:');
		const validationError = validateSubject(subject);
		if (!validationError) break;
		error(validationError);
		const remaining = SUBJECT_MAX_LENGTH - subject.length;
		if (subject.length > 0) {
			println(
				`  ${c.dim}${subject.length} chars used, ${Math.abs(remaining)} ${remaining < 0 ? 'over limit' : 'remaining'}${c.reset}`
			);
		}
	}

	// --- 9. Body ---
	label('Step 5 of 6 — Body (optional)');
	info('Explain the motivation for this change. What problem does it solve?');
	info('Max 100 chars per line.');
	const body = await promptMultiline('Body (optional):');

	// --- 10. Issue references ---
	label('Step 6 of 6 — Issue references (optional)');
	info('Reference GitHub issue numbers only. Comma-separated e.g: 12, 34 or #12, #34');
	info('Press Enter to skip if there are no related issues.');

	let issues = '';
	while (true) {
		issues = await prompt('Issues:');
		if (!issues) break;
		const parts = issues
			.split(',')
			.map((i) => i.trim())
			.filter(Boolean);
		const allNumeric = parts.every((i) => /^#?\d+$/.test(i));
		if (allNumeric) break;
		error('Only issue numbers are valid here e.g. 12, 34 or #12, #34');
	}

	// --- 11. Preview ---
	divider();
	const message = buildCommitMessage({
		type: selectedType,
		scope: selectedScope,
		isBreaking,
		breakingDescription,
		subject,
		body,
		issues
	});

	label('Commit message preview:');
	println(`\n${c.bold}${c.white}${message}${c.reset}\n`);
	divider();

	// --- 12. Confirm and commit ---
	const doCommit = await confirm('Create this commit?', true);
	if (!doCommit) {
		info('Commit aborted. Nothing was written.');
		Deno.exit(0);
	}

	const { code, stderr } = await run(['git', 'commit', '-m', message]);
	if (code !== 0) {
		error('Git commit failed:');
		println(stderr);
		Deno.exit(1);
	}

	success('Commit created successfully.');

	// Show the new commit
	const { stdout: newCommit } = await run(['git', 'log', '--oneline', '-1']);
	println(`\n  ${c.dim}${newCommit}${c.reset}\n`);
}

main().catch((err) => {
	error(`Unexpected error: ${err.message}`);
	Deno.exit(1);
});
