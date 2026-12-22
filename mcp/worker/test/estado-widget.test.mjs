import { readFileSync } from 'node:fs';
import { runInNewContext } from 'node:vm';
import assert from 'node:assert/strict';
import { test } from 'node:test';

const html = readFileSync(new URL('../src/vistas/comun.html', import.meta.url), 'utf8');
const script = html.match(/<script>([\s\S]*?)<\/script>/)[1];

async function montar({ id, api, almacenamiento = new Map() } = {}) {
  const listeners = new Map();
  const padre = { postMessage() {} };
  const window = {
    openai: api,
    parent: padre,
    console,
    addEventListener(tipo, f) { listeners.set(tipo, f); },
    sessionStorage: {
      getItem: clave => almacenamiento.get(clave) ?? null,
      setItem: (clave, valor) => almacenamiento.set(clave, valor),
    },
  };
  const context = {
    window,
    document: { documentElement: { setAttribute() {} } },
    requestAnimationFrame() {},
  };
  runInNewContext(script, context);
  listeners.get('message')({ source: padre, data: {
    jsonrpc: '2.0', id: 1, result: { hostContext: { toolInfo: id === undefined ? undefined : { id } } },
  } });
  await Promise.resolve();
  return context.Vista;
}

function apiEstado(inicial) {
  return { widgetState: inicial, setWidgetState(estado) { this.widgetState = estado; } };
}

test('ChatGPT persiste la confirmación al remontar la misma vista, sin tocar otros campos', async () => {
  const api = apiEstado({ modelContent: 'ejemplo', imageIds: ['prueba'], privateContent: { otraVista: { seleccion: 1 } } });
  const almacenamiento = new Map([['economia:7:guardado', 'antiguo']]);
  const vista = await montar({ id: 7, api, almacenamiento });
  assert.equal(vista.recordar('guardado'), null);
  vista.recordar('guardado', '1');
  assert.equal(vista.recordar('guardado'), '1');
  assert.equal(api.widgetState.privateContent.economia.guardado, '1');
  assert.equal(api.widgetState.privateContent.otraVista.seleccion, 1);
  assert.equal(api.widgetState.modelContent, 'ejemplo');
  assert.equal(api.widgetState.imageIds[0], 'prueba');
  assert.equal(almacenamiento.get('economia:7:guardado'), 'antiguo');
  assert.equal((await montar({ id: 7, api, almacenamiento })).recordar('guardado'), '1');
});

test('otra llamada ChatGPT, incluso con el mismo identificador, no hereda la marca', async () => {
  const almacenamiento = new Map([['economia:7:guardado', '1']]);
  const primera = await montar({ id: 7, api: apiEstado({}), almacenamiento });
  primera.recordar('guardado', '1');
  const segunda = await montar({ id: 7, api: apiEstado({}), almacenamiento });
  assert.equal(segunda.recordar('guardado'), null);
});

test('sin ID de herramienta, la instancia ChatGPT persiste su marca', async () => {
  const api = apiEstado(null);
  const primera = await montar({ api });
  primera.recordar('enviada', '1');
  assert.equal((await montar({ api })).recordar('enviada'), '1');
  assert.equal((await montar({ api: apiEstado(null) })).recordar('enviada'), null);
});

test('Claude conserva memoria y sessionStorage por ID, incluido 0', async () => {
  const almacenamiento = new Map();
  const primera = await montar({ id: 0, almacenamiento });
  primera.recordar('hecha', '1');
  assert.equal((await montar({ id: 0, almacenamiento })).recordar('hecha'), '1');
  assert.equal((await montar({ id: 1, almacenamiento })).recordar('hecha'), null);
});

test('si Claude omite el ID, la memoria no se comparte entre llamadas', async () => {
  const almacenamiento = new Map([['economia::guardado', '1']]);
  const primera = await montar({ almacenamiento });
  assert.equal(primera.recordar('guardado'), null);
  primera.recordar('guardado', '1');
  assert.equal(primera.recordar('guardado'), '1');
  assert.equal((await montar({ almacenamiento })).recordar('guardado'), null);
});

test('si el estado ChatGPT está bloqueado, las confirmaciones funcionan en memoria', async () => {
  const api = { get widgetState() { throw new Error('bloqueado'); }, setWidgetState() { throw new Error('bloqueado'); } };
  const almacenamiento = new Map([['economia:7:guardado', '1']]);
  const vista = await montar({ id: 7, api, almacenamiento });
  assert.equal(vista.recordar('guardado'), null);
  vista.recordar('guardado', '1');
  assert.equal(vista.recordar('guardado'), '1');
});
