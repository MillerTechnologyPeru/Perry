// ELECTRON_RUN_AS_NODE=1 perry /path/to/VSCodium.app/Contents/MacOS/VSCodium /absolute/path/to/test-vscodium-watcher.cjs
// Test the Intel app's bundled Parcel watcher without loading the editor.
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const assert = require('node:assert/strict');
const watcher = require(path.resolve(path.dirname(process.execPath),
    '../Resources/app/node_modules.asar.unpacked/@parcel/watcher/build/Release/watcher.node'));

async function test() {
    const base = fs.mkdtempSync(path.join(fs.realpathSync(os.tmpdir()), 'perry-watch-'));
    const dir = path.join(base, 'project');
    fs.mkdirSync(dir);
    const target = path.join(dir, 'south.txt');
    const temp = path.join(dir, 'next.txt');
    const options = {backend: 'fs-events'};
    let pending;
    function receive(error, events) {
        if (error) return pending?.reject(error);
        for (const event of events) {
            if (event.path === pending?.file) pending.resolve(event.type);
        }
    }
    async function check(label, change, file = target, expected = 'update') {
        let timer;
        try {
            const type = await new Promise((resolve, reject) => {
                pending = {resolve, reject, file};
                timer = setTimeout(() => reject(new Error(label + ' timed out')), 5000);
                change();
            });
            assert.equal(type, expected, label);
            console.log('PASS', label);
        } finally {
            pending = undefined;
            clearTimeout(timer);
        }
    }
    try {
        fs.writeFileSync(target, 'Cedar');
        await watcher.subscribe(dir, receive, options);
        try {
            await check('in-place edit', () => fs.appendFileSync(target, ' grove'));
            await check('atomic replacement', () => {
                fs.writeFileSync(temp, 'Oak trail');
                // Parcel suppresses equal mtimes even when the inode changes.
                const next = new Date(fs.statSync(target).mtimeMs + 2000);
                fs.utimesSync(temp, next, next);
                fs.renameSync(temp, target);
            });
            const nested = path.join(dir, 'sources', 'lib', 'index.js');
            await check('file created with its parent directories', () => {
                fs.mkdirSync(path.dirname(nested), {recursive: true});
                fs.writeFileSync(nested, 'const value = 1;');
            }, nested, 'create');
            await check('later edit inside new directory', () => {
                fs.appendFileSync(nested, '\n');
                const next = new Date(fs.statSync(nested).mtimeMs + 2000);
                fs.utimesSync(nested, next, next);
            }, nested);
            // Moving a populated folder guarantees the file predates its watch.
            const staged = path.join(base, 'staged');
            fs.mkdirSync(staged);
            fs.writeFileSync(path.join(staged, 'readme.txt'), 'hello');
            const imported = path.join(dir, 'imported');
            await check('file inside imported folder', () => {
                fs.renameSync(staged, imported);
            }, path.join(imported, 'readme.txt'), 'create');

            // Registering a populated folder should also report its links.
            const links = path.join(base, 'links');
            fs.mkdirSync(links);
            fs.symlinkSync('../imported/readme.txt', path.join(links, 'shortcut'));
            const moved = path.join(dir, 'links');
            await check('symlink inside imported folder', () => {
                fs.renameSync(links, moved);
            }, path.join(moved, 'shortcut'), 'create');
            assert.equal(fs.readFileSync(path.join(moved, 'shortcut'), 'utf8'), 'hello');

            const bundle = path.join(base, 'bundle');
            fs.mkdirSync(path.join(bundle, 'docs', 'empty'), {recursive: true});
            const empty = path.join(dir, 'bundle', 'docs', 'empty');
            await check('empty folder inside imported tree', () => {
                fs.renameSync(bundle, path.join(dir, 'bundle'));
            }, empty, 'create');
            const child = path.join(empty, 'index.txt');
            await check('first file in imported empty folder', () => {
                fs.writeFileSync(child, 'hello');
            }, child, 'create');

            const direct = path.join(dir, 'direct.txt');
            await check('link created in watched folder', () => {
                fs.symlinkSync('south.txt', direct);
            }, direct, 'create');
            assert.equal(fs.readFileSync(direct, 'utf8'), 'Oak trail');
            await check('link removed from watched folder', () => {
                fs.unlinkSync(direct);
            }, direct, 'delete');
            assert.equal(fs.readFileSync(target, 'utf8'), 'Oak trail');

            // The host can store canonically equivalent names as distinct entries.
            const composed = path.join(dir, 'caf\u00e9');
            const decomposed = path.join(dir, 'cafe\u0301');
            await check('composed directory', () => fs.mkdirSync(composed), composed, 'create');
            // Lookup can succeed via an alternate spelling. Probe distinct creation instead.
            fs.mkdirSync(path.join(base, path.basename(composed)));
            try {
                fs.mkdirSync(path.join(base, path.basename(decomposed)));
            } catch (error) {
                if (error.code !== 'EEXIST') throw error;
                return;
            }

            await check('decomposed sibling directory', () => fs.mkdirSync(decomposed), decomposed, 'create');
            assert.notEqual(fs.statSync(composed).ino, fs.statSync(decomposed).ino);
            await check('remove composed directory', () => fs.rmdirSync(composed), composed, 'delete');
            const sibling = path.join(decomposed, 'notes.txt');
            await check('file in surviving directory', () => fs.writeFileSync(sibling, 'ok'), sibling, 'create');
            const first = composed + '.txt';
            const second = decomposed + '.txt';
            await check('composed link', () => fs.symlinkSync('south.txt', first), first, 'create');
            await check('decomposed sibling link', () => fs.symlinkSync('south.txt', second), second, 'create');
            await check('remove composed link', () => fs.unlinkSync(first), first, 'delete');
            assert.equal(fs.readFileSync(second, 'utf8'), 'Oak trail');
            // The macOS editor normalizes names from directory listings to NFC.
            const lookup = path.join(composed, 'notes.txt');
            assert.equal(fs.statSync(composed).ino, fs.statSync(decomposed).ino);
            assert.deepEqual(fs.readdirSync(composed), ['notes.txt']);
            assert.equal(fs.readFileSync(lookup, 'utf8'), 'ok');
            console.log('PASS normalized directory and child lookup');

            fs.writeFileSync(lookup, 'edited');
            assert.equal(fs.readFileSync(sibling, 'utf8'), 'edited');
            assert.throws(() => fs.writeFileSync(lookup, 'lost', {flag: 'wx'}), {code: 'EEXIST'});
            assert.equal(fs.readFileSync(sibling, 'utf8'), 'edited');
            assert.deepEqual(fs.readdirSync(decomposed), ['notes.txt']);
            assert(!fs.readdirSync(dir).includes(path.basename(composed)));
            console.log('PASS save through normalized parent and exclusive create');

            const fresh = path.join(composed, 'fresh.txt');
            fs.writeFileSync(fresh, 'new', {flag: 'wx'});
            assert.equal(fs.readFileSync(path.join(decomposed, 'fresh.txt'), 'utf8'), 'new');
            assert.throws(() => fs.writeFileSync(path.join(composed, 'missing', 'lost.txt'), 'x'),
                {code: 'ENOENT'});
            assert.throws(() => fs.writeFileSync(path.join(dir, 'Caf\u00e9', 'lost.txt'), 'x'),
                {code: 'ENOENT'});
            console.log('PASS new file in normalized parent and missing directory error');

            const link = path.join(decomposed, 'alias.txt');
            fs.symlinkSync('notes.txt', link);
            const {O_WRONLY, O_CREAT, O_NOFOLLOW} = fs.constants;
            assert.throws(() => fs.openSync(path.join(composed, 'alias.txt'), O_WRONLY | O_CREAT | O_NOFOLLOW),
                {code: 'ELOOP'});
            assert.equal(fs.readFileSync(sibling, 'utf8'), 'edited');
            console.log('PASS no-follow through normalized parent');

            const renamedChild = path.join(composed, 'renamedChild.txt');
            fs.renameSync(fresh, renamedChild);
            assert.equal(fs.readFileSync(path.join(decomposed, 'renamedChild.txt'), 'utf8'), 'new');
            assert(!fs.readdirSync(decomposed).includes('fresh.txt'));
            console.log('PASS rename within normalized parent');

            const exportedChild = path.join(base, 'exportedChild.txt');
            fs.renameSync(renamedChild, exportedChild);
            fs.renameSync(exportedChild, lookup);
            assert.equal(fs.readFileSync(sibling, 'utf8'), 'new');
            assert(!fs.existsSync(exportedChild));
            console.log('PASS move out and replace through normalized parent');

            assert.throws(() => fs.renameSync(path.join(composed, 'Notes.txt'), exportedChild), {code: 'ENOENT'});
            assert.throws(() => fs.renameSync(lookup, path.join(composed, 'missing', 'lost.txt')),
                {code: 'ENOENT'});
            assert.equal(fs.readFileSync(sibling, 'utf8'), 'new');
            fs.renameSync(path.join(composed, 'alias.txt'), exportedChild);
            assert.equal(fs.readlinkSync(exportedChild), 'notes.txt');
            assert(!fs.existsSync(link));
            console.log('PASS exact leaf, missing parent and symlink rename');

            const file = path.join(base, 'r\u00e9sum\u00e9.txt');
            fs.writeFileSync(file, 'draft');
            assert.equal(fs.readFileSync(file.normalize('NFD'), 'utf8'), 'draft');
            assert.equal(fs.existsSync(path.join(base, 'r\u00e9sum\u00e9\uff0etxt')), false);
            console.log('PASS reverse lookup without compatibility folding');
        } finally {
            await watcher.unsubscribe(dir, receive, options);
        }
    } finally {
        fs.rmSync(base, {recursive: true, force: true});
    }
}

test().catch(error => {
    console.error(error);
    process.exitCode = 1;
});
