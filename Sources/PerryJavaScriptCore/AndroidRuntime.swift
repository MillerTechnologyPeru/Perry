#if os(Android)

// The script an isolate runs first. Android's engine (androidx.javascriptengine, V8 in a WebView sandbox) is
// asynchronous and hands back only strings, so a JSContext is an isolate and JavaScript values stay in it:
// the host holds handles (numbers) and asks for what it needs. Every request is a call to __p.x, which does
// one thing and answers with a JSON string: {"v": value} or {"x": exception}, and "c": the calls the script
// made to native code meanwhile. See Documentation/Plans/android-javascriptcore.md.
//
// Values cross as JSON. A string, boolean or null is itself and a finite number is a number; the rest are
// arrays: [0] undefined, [1, "NaN" | "Infinity" | "-Infinity" | "-0"] a number JSON has not, [2, handle, kind]
// an object of the isolate (kind: a array, d date, f function, e error, r regexp, y symbol, b bigint, o other),
// [3, id] a native object or block as the script sees it, and, only from the host, [4, [values]] an array,
// [5, [[key, value]...]] an object, [6, milliseconds] a date, [7, id, void] a block, [8, id, {p, m}] an exported
// object with properties [name, value, setter id] and methods [name, id, void], [9, id, {m}] an exported class.
let javaScriptRuntime = #"""
(function (g) {
  var H = new Map(), IDS = new Map(), nextHandle = 1;       // handle -> value, value -> handle
  H.set(0, g); IDS.set(g, 0);
  var NP = new Map(), NID = new Map(), SNAP = new Map();    // native id -> its stand-in, back, and property snapshots
  var calls = [], pending = new Map(), nextCall = 1;
  var indirectEval = g.eval;

  function E(v) {
    var t = typeof v;
    if (t === 'string' || t === 'boolean') return v;
    if (t === 'undefined') return [0];
    if (t === 'number') return isFinite(v) ? (v === 0 && 1 / v < 0 ? [1, '-0'] : v) : [1, String(v)];
    if (v === null) return null;
    var native = NID.get(v);
    if (native !== undefined) return [3, native];
    var id = IDS.get(v);
    if (id === undefined) { id = nextHandle++; IDS.set(v, id); H.set(id, v); }
    var kind = 'o';
    if (t === 'function') kind = 'f';
    else if (t === 'symbol') kind = 'y';
    else if (t === 'bigint') kind = 'b';
    else if (Array.isArray(v)) kind = 'a';
    else if (v instanceof Date) kind = 'd';
    else if (v instanceof Error) kind = 'e';
    else if (v instanceof RegExp) kind = 'r';
    return [2, id, kind];
  }

  // A value as plain data, deeply, for toObject, toArray and toDictionary.
  function P(v, depth) {
    if (v === null || (typeof v !== 'object' && typeof v !== 'function')) return E(v);
    var native = NID.get(v);
    if (native !== undefined) return [3, native];
    if (typeof v === 'function' || depth > 16) return E(v);
    if (Array.isArray(v)) return [4, v.map(function (x) { return P(x, depth + 1); })];
    if (v instanceof Date) return [6, v.getTime()];
    var pairs = [], keys = Object.keys(v);
    for (var i = 0; i < keys.length; i++) {
      var x = v[keys[i]];
      if (x !== undefined) pairs.push([keys[i], P(x, depth + 1)]);
    }
    return [5, pairs];
  }

  function send(id, self, args, isVoid) {
    var call = nextCall++, list = [];
    for (var i = 0; i < args.length; i++) list.push(E(args[i]));
    calls.push([call, id, E(self), list]);
    if (isVoid) return undefined;
    return new Promise(function (resolve, reject) { pending.set(call, [resolve, reject]); });
  }

  function callable(id, isVoid) {
    var f = NP.get(id);
    if (f) return f;
    f = function () { return send(id, this, arguments, isVoid); };
    NP.set(id, f); NID.set(f, id);
    return f;
  }

  function update(id, props) {
    var snapshot = SNAP.get(id);
    for (var i = 0; i < props.length; i++) snapshot[props[i][0]] = D(props[i][1]);
  }

  function accessor(o, snapshot, name, setter) {
    Object.defineProperty(o, name, {
      enumerable: true, configurable: true,
      get: function () { return snapshot[name]; },
      set: setter ? function (v) { snapshot[name] = v; send(setter, o, [v], true); } : undefined
    });
  }

  function exported(id, d) {
    var o = NP.get(id), props = d.p || [], methods = d.m || [];
    if (!o) {
      o = {};
      NP.set(id, o); NID.set(o, id);
      var snapshot = {};
      SNAP.set(id, snapshot);
      for (var i = 0; i < methods.length; i++) o[methods[i][0]] = (function (m) {
        return function () { return send(m[1], this, arguments, m[2]); };
      })(methods[i]);
      for (var j = 0; j < props.length; j++) accessor(o, snapshot, props[j][0], props[j][2]);
    }
    update(id, props);
    return o;
  }

  function D(s) {
    if (s === null || typeof s !== 'object') return s;
    switch (s[0]) {
      case 0: return undefined;
      case 1: return s[1] === '-0' ? -0 : Number(s[1]);
      case 2: return H.get(s[1]);
      case 3: return NP.get(s[1]);
      case 4: return s[1].map(D);
      case 5: { var o = {}; for (var i = 0; i < s[1].length; i++) Object.defineProperty(o, s[1][i][0], { value: D(s[1][i][1]), writable: true, enumerable: true, configurable: true }); return o; }
      case 6: return new Date(s[1]);
      case 7: return callable(s[1], s[2]);
      case 8: case 9: return exported(s[1], s[2]);
    }
  }

  var OPS = {
    ev: function (a) { return indirectEval(a[0]); },
    dec: function (a) { return D(a[0]); },
    get: function (a) { return D(a[0])[D(a[1])]; },
    set: function (a) { D(a[0])[D(a[1])] = D(a[2]); },
    has: function (a) { return D(a[1]) in Object(D(a[0])); },
    del: function (a) { return delete D(a[0])[D(a[1])]; },
    def: function (a) { Object.defineProperty(D(a[0]), D(a[1]), D(a[2])); },
    call: function (a) { return D(a[0]).apply(D(a[1]), a[2].map(D)); },
    ctor: function (a) { return Reflect.construct(D(a[0]), a[1].map(D)); },
    inv: function (a) { var o = D(a[0]); return o[a[1]].apply(o, a[2].map(D)); },
    eq: function (a) { return D(a[0]) === D(a[1]); },
    eql: function (a) { return D(a[0]) == D(a[1]); },
    inst: function (a) { return D(a[0]) instanceof D(a[1]); },
    str: function (a) { return String(D(a[0])); },
    num: function (a) { return Number(D(a[0])); },
    bool: function (a) { return !!D(a[0]); },
    plain: function (a) { return { plain: P(D(a[0]), 0) }; },
    flush: function () { },
    settle: function (a) {
      var results = a[0], syncs = a[1];
      for (var i = 0; i < syncs.length; i++) update(syncs[i][0], syncs[i][1]);
      for (var j = 0; j < results.length; j++) {
        var r = results[j], p = pending.get(r[0]);
        pending.delete(r[0]);
        if (p) { if (r[1]) p[0](D(r[2])); else p[1](D(r[2])); }
      }
    }
  };

  Object.defineProperty(g, '__p', { value: {
    x: function (released, op, args) {
      for (var i = 0; i < released.length; i++) { IDS.delete(H.get(released[i])); H.delete(released[i]); }
      var out = {};
      try {
        var result = OPS[op](args);
        out.v = (result && result.plain !== undefined && op === 'plain') ? result.plain : E(result);
      } catch (e) { out.x = E(e); }
      if (calls.length) { out.c = calls; calls = []; }
      return JSON.stringify(out);
    }
  } });
  return 'ready';
})(globalThis)
"""#

#endif
