// ELECTRON_RUN_AS_NODE=1 perry /path/to/VSCodium.app/Contents/MacOS/VSCodium /absolute/path/to/test-vscodium-terminal.cjs
// Also tested with "Visual Studio Code.app/Contents/MacOS/Code" in place of the VSCodium executable.
// Exercise the Intel bundle's node-pty and spawn-helper with a local Bash.
const fs = require('node:fs');
const path = require('node:path');
const pty = require(path.resolve(path.dirname(process.execPath), '../Resources/app/node_modules.asar/node-pty'));
const home = fs.realpathSync(require('node:os').tmpdir());
fs.accessSync('/bin/bash', fs.constants.X_OK);
const shell = pty.spawn('/bin/bash', ['--noprofile', '--norc'], {
    cwd: home, cols: 74, rows: 24,
    env: {HOME: home, PATH: '/usr/bin:/bin', TERM: 'dumb', PS1: 'ready> '}
});

let output = '';
let step = 0;
const timeout = setTimeout(() => {
    console.error('Terminal timed out at step', step, output);
    process.exitCode = 1;
    shell.kill();
}, 10000);

shell.onData(data => {
    output += data;
    if (step === 0 && output.includes('ready> ')) {
        step++;
        shell.write('[[ $- == *m* ]] || exit 11; stty size\r');
    } else if (step === 1 && output.includes('\r\n24 74\r\n')) {
        step++;
        shell.resize(92, 31);
        // Bash prints the job description before it transfers the terminal.
        // Have the job report both transitions from its own process group.
        shell.write("stty size; sh -c 'echo running; " +
            'while [ "$(ps -o tpgid= -p $$)" -eq $$ ]; do sleep .05; done; echo background; ' +
            'until [ "$(ps -o tpgid= -p $$)" -eq $$ ]; do sleep .05; done; ' +
            "echo foreground; exec sleep 30'\r");
    } else if (step === 2 && output.includes('\r\nrunning\r\n')) {
        step++;
        shell.write('\x1a');
    } else if (step === 3 && output.includes('Stopped') && output.endsWith('ready> ')) {
        step++;
        shell.write('bg && jobs -r\r');
    } else if (step === 4 && output.includes('Running') && output.includes('background\r\n')) {
        step++;
        shell.write('fg\r');
    } else if (step === 5 && output.includes('\r\nforeground\r\n')) {
        step++;
        shell.write('\x03');
    } else if (step === 6 && output.endsWith('ready> ')) {
        step++;
        shell.write('exit "$(( $? == 130 ? 0 : 12 ))"\r');
    }
});
shell.onExit(({exitCode, signal}) => {
    clearTimeout(timeout);
    if (exitCode || signal || step !== 7 || !output.includes('\r\n31 92\r\n')) {
        console.error({exitCode, signal, step, output});
        process.exitCode = 1;
    } else {
        checkSignal();
        console.log('PASS Bash job control, resize from 24x74 to 31x92, Ctrl-Z, bg, fg and Ctrl-C');
    }
});

// A host shell terminates itself, but node-pty reports the signal to a
// macOS caller. SIGUSR1 is 30 on Darwin and 10 on Linux x86_64.
function checkSignal() {
    const child = pty.spawn('/bin/sh', ['-c', 'kill -USR1 $$'], {
        cwd: home, env: {HOME: home, PATH: '/usr/bin:/bin', TERM: 'dumb'}
    });
    const timer = setTimeout(() => {
        console.error('Timed out waiting for SIGUSR1');
        process.exitCode = 1;
        child.kill();
    }, 5000);
    child.onData(() => {});
    child.onExit(({exitCode, signal}) => {
        clearTimeout(timer);
        if (exitCode !== 0 || signal !== 30) {
            console.error('Expected Darwin SIGUSR1 (30)', {exitCode, signal});
            process.exitCode = 1;
        } else {
            console.log('PASS node-pty reports Darwin SIGUSR1 (30)');
        }
    });
}
