// digitaljs_sim.js - Run a DigitalJS circuit of `top` without a web browser.
//
// Usage: node digitaljs_sim.js <top.digitaljs.json> <cycles> <signature-words>
//
// Resets the core, runs it for <cycles> clock cycles, and follows the stores
// into the signature window (0x2000_0100). Prints the words of the window, one
// per line. Used by run_digitaljs.sh, which compares them with a .sig file.
'use strict';
const fs = require('fs');
const { HeadlessCircuit } = require('digitaljs');
const { Vector3vl } = require('3vl');

const [file, cyclesArg, wordsArg] = process.argv.slice(2);
const cycles = Number(cyclesArg);
const words = Number(wordsArg);
if (!file || !(cycles > 0) || !(words > 0)) {
  console.error('usage: digitaljs_sim.js <top.digitaljs.json> <cycles> <signature-words>');
  process.exit(2);
}
const SIG_BASE = 0x20000100;

// The circuit has widgets for the web page (clock, button, number display).
// Replace them with plain inputs and outputs that this script can drive.
const circuitJson = JSON.parse(fs.readFileSync(file, 'utf8'));
const widgets = { Clock: 'Input', Button: 'Input', NumDisplay: 'Output', Lamp: 'Output' };
for (const dev of Object.values(circuitJson.devices)) {
  if (widgets[dev.type]) {
    if (widgets[dev.type] === 'Input') dev.bits = 1;
    dev.type = widgets[dev.type];
  }
}

const circuit = new HeadlessCircuit(circuitJson);
const cells = circuit._graph.getElements();
const input = (net) => cells.find((c) => c.get('type') === 'Input' && c.get('net') === net);
const output = (net) => cells.find((c) => c.get('type') === 'Output' && c.get('net') === net);
const clk = input('clk');
const reset = input('reset');

const settle = () => {
  for (let i = 0; circuit.hasPendingEvents; i++) {
    if (i > 100000) throw new Error('the circuit does not become stable');
    circuit.updateGates();
  }
};
const drive = (cell, value) => { cell.setInput(Vector3vl.fromBool(value)); settle(); };
const tick = () => { drive(clk, true); drive(clk, false); };
const read = (net) => {
  const v = Object.values(output(net).get('inputSignals'))[0];
  if (!v.isFullyDefined) throw new Error(`${net} has undefined bits: ${v.toBin()}`);
  return parseInt(v.toBin(), 2);
};

drive(clk, false);
drive(reset, true);
for (let i = 0; i < 3; i++) tick();
drive(reset, false);

const mem = new Array(words).fill(0);
for (let i = 0; i < cycles; i++) {
  if (read('MemWrite') === 1) {
    const index = Math.floor((read('DataAdr') - SIG_BASE) / 4);
    if (index >= 0 && index < words) {
      const strobe = read('MemWStrb');
      let mask = 0;
      for (let b = 0; b < 4; b++) if (strobe & (1 << b)) mask |= 0xff << (8 * b);
      mem[index] = (mem[index] & ~mask) | (read('WriteData') & mask);
    }
  }
  tick();
}
for (const w of mem) console.log((w >>> 0).toString(16).padStart(8, '0'));
