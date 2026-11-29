// Standalone ARM64 portability test; no Apple binaries, credentials or network.
(function (root) {
  async function run(factory) {
    const uc = await factory();
    const e = new uc.Unicorn(uc.ARCH_ARM64, uc.MODE_ARM);
    const code = 0x10000n, data = 0x20000n;
    const insns = [0xd2800500, 0x91000800, 0xf9000020, 0xf9400022];
    const bytes = new Uint8Array(insns.length * 4);
    const view = new DataView(bytes.buffer);
    insns.forEach((word, i) => view.setUint32(i * 4, word, true));
    const requireOK = (condition, message) => { if (!condition) throw Error(message); };
    try {
      e.mem_map(code, 4096, uc.PROT_READ | uc.PROT_WRITE);
      e.mem_write(code, Array.from(bytes));
      e.mem_protect(code, 4096, uc.PROT_READ | uc.PROT_EXEC);
      e.mem_map(data, 4096, uc.PROT_READ | uc.PROT_WRITE);
      e.reg_write_i64(uc.ARM64_REG_X1, data);
      let hooks = 0;
      e.hook_add(uc.HOOK_CODE, () => { hooks++; }, {}, code, code + BigInt(bytes.length));
      e.emu_start(code, code + BigInt(bytes.length), 0, 16);
      requireOK(e.reg_read_i64(uc.ARM64_REG_X0) === 42n, "arithmetic");
      requireOK(e.reg_read_i64(uc.ARM64_REG_X2) === 42n, "register/memory load");
      const actual = Uint8Array.from(e.mem_read(data, 8));
      requireOK(new DataView(actual.buffer).getBigUint64(0, true) === 42n, "memory store");
      requireOK(hooks === 4, "instruction hook");
      return { arithmetic: true, memory: true, hooks, architecture: "arm64", result: 42 };
    } finally { e.close(); }
  }
  root.runARM64Probe = run;
  if (typeof module !== "undefined" && module.exports) module.exports = run;
})(globalThis);
