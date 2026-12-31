// Run with the Intel VSCodium executable in ELECTRON_RUN_AS_NODE mode.
// Pass the extracted macOS x64 dugite-native directory as the first argument.
const assert = require('node:assert/strict');
const {execFile} = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const pkg = path.resolve(process.argv[2]);
const git = path.join(pkg, 'bin/git');
const cwd = fs.mkdtempSync(path.join(os.tmpdir(), 'codium-git-'));
const env = {
    HOME: cwd, PATH: '/usr/bin:/bin', LC_ALL: 'C',
    GIT_CONFIG_NOSYSTEM: '1', GIT_CONFIG_GLOBAL: '/dev/null',
    GIT_EXEC_PATH: path.join(pkg, 'libexec/git-core'),
    GIT_TEMPLATE_DIR: path.join(pkg, 'share/git-core/templates'),
};

function run(args, input = '') {
    return new Promise((resolve, reject) => {
        const child = execFile(git, args, {cwd, env, timeout: 15000}, (err, stdout) => {
            if (err) reject(err);
            else resolve(stdout);
        });
        child.stdin.end(input);
    });
}

async function check() {
    console.log((await run(['--version'])).trim());
    await run(['init', '-q', '-b', 'main']);
    assert.ok(process.env.GIT_AUTHOR_NAME && process.env.GIT_AUTHOR_EMAIL, 'Set GIT_AUTHOR_NAME and GIT_AUTHOR_EMAIL');
    await run(['config', 'user.name', process.env.GIT_AUTHOR_NAME]);
    await run(['config', 'user.email', process.env.GIT_AUTHOR_EMAIL]);
    const file = path.join(cwd, 'north.txt');
    const original = 'Cedar path\nWillow\n';
    const edited = 'Cedar path\nWillow grove\n';
    fs.writeFileSync(file, original);
    await run(['add', '--', 'north.txt']);
    await run(['commit', '-qm', 'Add north route']);
    fs.writeFileSync(file, edited);
    fs.writeFileSync(path.join(cwd, 'west.txt'), 'Maple\n');
    const status = () => run(['status', '-z', '-uall']);
    const show = rev => run(['show', '--textconv', rev + ':north.txt']);
    // The extension reads the base and index while refreshing status.
    assert.deepEqual(await Promise.all([show('HEAD'), show(''), status()]),
        [original, original, ' M north.txt\0?? west.txt\0']);
    await run(['add', '-A', '--', 'north.txt']);
    assert.equal(await show(''), edited);
    assert.equal(await status(), 'M  north.txt\0?? west.txt\0');
    await run(['-c', 'user.useConfigOnly=true', 'commit', '--quiet', '--file', '-'], 'Clarify north route\n');
    assert.equal(await run(['log', '-1', '--format=%s']), 'Clarify north route\n');
    assert.equal(await show('HEAD'), edited);
    assert.equal(await show('HEAD^'), original);
    assert.equal(await status(), '?? west.txt\0');
    await run(['fsck', '--full']);
    console.log('PASS concurrent reads, selective staging, commit via stdin and fsck');
}

check().catch(err => {
    console.error(err);
    process.exitCode = 1;
}).finally(() => fs.rmSync(cwd, {recursive: true, force: true}));
