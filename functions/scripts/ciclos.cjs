// Execute apenas com os três emuladores em execução; não modifica relógios.
if (process.env.GCLOUD_PROJECT !== 'demo-lavanderon' || !['127.0.0.1:8080', 'localhost:8080'].includes(process.env.FIRESTORE_EMULATOR_HOST) || !['127.0.0.1:9099', 'localhost:9099'].includes(process.env.FIREBASE_AUTH_EMULATOR_HOST))
    throw new Error('Configure exclusivamente os emuladores demo-lavanderon.');
const endpoint = 'http://127.0.0.1:5001/demo-lavanderon/southamerica-east1/processarCiclosLocal';
let executando = false;
async function tick() { if (executando)
    return; executando = true; try {
    const r = await fetch(endpoint, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ data: {} }), signal: AbortSignal.timeout(45000), redirect: 'error' });
    if (!r.ok)
        console.error('Tick falhou:', r.status, await r.text());
}
catch (e) {
    console.error('Tick falhou:', e.message);
}
finally {
    executando = false;
} }
console.log('Processador local de ciclos iniciado.');
tick();
setInterval(tick, 15000);
