import { assertEquals } from "../_shared/ai/assert.ts";
import { DeleteAccountDeps, handleDeleteAccount } from "./handler.ts";

const CALLER = "11111111-1111-1111-1111-111111111111";
const OTHER = "22222222-2222-2222-2222-222222222222";
const VALID_JWT = "jeton.valide.appelant";

interface Setup {
  deps: DeleteAccountDeps;
  checkedTokens: string[];
  deleted: string[];
}

function setup(opts: { deleteFails?: boolean; getUserThrows?: boolean } = {}): Setup {
  const checkedTokens: string[] = [];
  const deleted: string[] = [];
  return {
    checkedTokens,
    deleted,
    deps: {
      getUserId(jwt) {
        checkedTokens.push(jwt);
        if (opts.getUserThrows) return Promise.reject(new Error("auth indisponible"));
        return Promise.resolve(jwt === VALID_JWT ? CALLER : null);
      },
      deleteUser(id) {
        if (opts.deleteFails) {
          return Promise.reject(new Error("détail interne : contrainte xyz, clé secrète abc"));
        }
        deleted.push(id);
        return Promise.resolve();
      },
    },
  };
}

function request(init: { method?: string; auth?: string; body?: unknown } = {}): Request {
  const headers = new Headers({ "Content-Type": "application/json" });
  if (init.auth !== undefined) headers.set("Authorization", init.auth);
  const method = init.method ?? "POST";
  return new Request("http://localhost/functions/v1/delete-account", {
    method,
    headers,
    body: method === "GET" ? undefined : JSON.stringify(init.body ?? {}),
  });
}

Deno.test("sans en-tête Authorization : 401 et rien n'est supprimé", async () => {
  const s = setup();
  const res = await handleDeleteAccount(request(), s.deps);
  assertEquals(res.status, 401);
  assertEquals(s.checkedTokens, []);
  assertEquals(s.deleted, []);
});

Deno.test("en-tête Authorization mal formé : 401", async () => {
  const s = setup();
  const res = await handleDeleteAccount(request({ auth: VALID_JWT }), s.deps);
  assertEquals(res.status, 401);
  assertEquals(s.deleted, []);
});

Deno.test("jeton invalide : 401 et rien n'est supprimé", async () => {
  const s = setup();
  const res = await handleDeleteAccount(request({ auth: "Bearer faux.jeton" }), s.deps);
  assertEquals(res.status, 401);
  assertEquals(s.checkedTokens, ["faux.jeton"]);
  assertEquals(s.deleted, []);
});

Deno.test("vérification du jeton en panne : 401, pas de suppression", async () => {
  const s = setup({ getUserThrows: true });
  const res = await handleDeleteAccount(request({ auth: `Bearer ${VALID_JWT}` }), s.deps);
  assertEquals(res.status, 401);
  assertEquals(s.deleted, []);
});

Deno.test("GET : 405 et rien n'est supprimé", async () => {
  const s = setup();
  const res = await handleDeleteAccount(
    request({ method: "GET", auth: `Bearer ${VALID_JWT}` }),
    s.deps,
  );
  assertEquals(res.status, 405);
  assertEquals(res.headers.get("Allow"), "POST");
  assertEquals(s.deleted, []);
});

Deno.test("jeton valide : supprime l'appelant et répond 200", async () => {
  const s = setup();
  const res = await handleDeleteAccount(request({ auth: `Bearer ${VALID_JWT}` }), s.deps);
  assertEquals(res.status, 200);
  assertEquals(await res.json(), { deleted: true });
  assertEquals(s.deleted, [CALLER]);
});

Deno.test("un autre user_id dans le corps est ignoré : seul l'appelant est supprimé", async () => {
  const s = setup();
  const res = await handleDeleteAccount(
    request({ auth: `Bearer ${VALID_JWT}`, body: { user_id: OTHER, id: OTHER } }),
    s.deps,
  );
  assertEquals(res.status, 200);
  assertEquals(s.deleted, [CALLER]);
});

Deno.test("échec de la suppression : 500 sans détail interne", async () => {
  const s = setup({ deleteFails: true });
  const originalError = console.error;
  const logs: unknown[][] = [];
  console.error = (...args: unknown[]) => logs.push(args);
  try {
    const res = await handleDeleteAccount(request({ auth: `Bearer ${VALID_JWT}` }), s.deps);
    assertEquals(res.status, 500);
    const text = await res.text();
    assertEquals(text.includes("détail interne"), false);
    assertEquals(text.includes("secrète"), false);
    // Le journal ne contient ni le jeton ni le détail de l'erreur.
    const logged = JSON.stringify(logs);
    assertEquals(logged.includes(VALID_JWT), false);
    assertEquals(logged.includes("détail interne"), false);
  } finally {
    console.error = originalError;
  }
});
