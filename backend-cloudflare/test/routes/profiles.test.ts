import { describe, it, expect, beforeAll, beforeEach } from "vitest";
import { env } from "cloudflare:test";
import { Hono } from "hono";
import { Env } from "../../src/types";
import { profileRoutes } from "../../src/routes/profiles";
import { applyMigrations, cleanDatabase, createTestUser, generateTestToken, authHeaders } from "../helpers/setup";

const db = env.DB;

function createApp() {
  const app = new Hono<{ Bindings: Env }>();
  app.route("/api/profiles", profileRoutes);
  return app;
}

let userId: string;
let token: string;

beforeAll(async () => {
  await applyMigrations(db);
});

beforeEach(async () => {
  await cleanDatabase(db);
  const user = await createTestUser(db, { id: "profile-user", email: "p@test.com" });
  userId = user.id;
  token = await generateTestToken(userId, "p@test.com");
});

describe("GET /api/profiles", () => {
  it("returns 401 without auth", async () => {
    const app = createApp();
    const res = await app.request("/api/profiles", {}, env);
    expect(res.status).toBe(401);
  });

  it("returns empty profiles for new user", async () => {
    const app = createApp();
    const res = await app.request("/api/profiles", { headers: authHeaders(token) }, env);
    expect(res.status).toBe(200);
    const body = await res.json();
    expect(body.profiles).toEqual([]);
  });
});

describe("POST /api/profiles", () => {
  it("creates a profile", async () => {
    const app = createApp();
    const res = await app.request("/api/profiles", {
      method: "POST",
      headers: authHeaders(token),
      body: JSON.stringify({ name: "Work" }),
    }, env);
    expect(res.status).toBe(201);
    const body = await res.json();
    expect(body.profile.name).toBe("Work");
    expect(body.profile.include_emojis).toBe(true); // converted from int
    expect(body.profile.is_default).toBe(false);
  });

  it("returns 400 when name is missing", async () => {
    const app = createApp();
    const res = await app.request("/api/profiles", {
      method: "POST",
      headers: authHeaders(token),
      body: JSON.stringify({ preset: "Casual & Witty" }),
    }, env);
    expect(res.status).toBe(400);
  });
});

describe("GET /api/profiles/:id", () => {
  it("returns a specific profile", async () => {
    const app = createApp();
    // Create first
    const createRes = await app.request("/api/profiles", {
      method: "POST",
      headers: authHeaders(token),
      body: JSON.stringify({ name: "Test" }),
    }, env);
    const { profile } = await createRes.json();

    const res = await app.request(`/api/profiles/${profile.id}`, {
      headers: authHeaders(token),
    }, env);
    expect(res.status).toBe(200);
    const body = await res.json();
    expect(body.profile.id).toBe(profile.id);
  });

  it("returns 404 for non-existent profile", async () => {
    const app = createApp();
    const res = await app.request("/api/profiles/non-existent", {
      headers: authHeaders(token),
    }, env);
    expect(res.status).toBe(404);
  });
});

describe("PUT /api/profiles/:id", () => {
  it("updates a profile", async () => {
    const app = createApp();
    const createRes = await app.request("/api/profiles", {
      method: "POST",
      headers: authHeaders(token),
      body: JSON.stringify({ name: "Original" }),
    }, env);
    const { profile } = await createRes.json();

    const res = await app.request(`/api/profiles/${profile.id}`, {
      method: "PUT",
      headers: authHeaders(token),
      body: JSON.stringify({ name: "Updated", max_length: 500 }),
    }, env);
    expect(res.status).toBe(200);
    const body = await res.json();
    expect(body.profile.name).toBe("Updated");
    expect(body.profile.max_length).toBe(500);
  });

  it("returns 404 when updating non-existent profile", async () => {
    const app = createApp();
    const res = await app.request("/api/profiles/fake-id", {
      method: "PUT",
      headers: authHeaders(token),
      body: JSON.stringify({ name: "Nope" }),
    }, env);
    expect(res.status).toBe(404);
  });
});

describe("DELETE /api/profiles/:id", () => {
  it("deletes a profile", async () => {
    const app = createApp();
    const createRes = await app.request("/api/profiles", {
      method: "POST",
      headers: authHeaders(token),
      body: JSON.stringify({ name: "ToDelete" }),
    }, env);
    const { profile } = await createRes.json();

    const res = await app.request(`/api/profiles/${profile.id}`, {
      method: "DELETE",
      headers: authHeaders(token),
    }, env);
    expect(res.status).toBe(200);
    const body = await res.json();
    expect(body.success).toBe(true);
  });

  it("returns 404 when deleting non-existent profile", async () => {
    const app = createApp();
    const res = await app.request("/api/profiles/fake-id", {
      method: "DELETE",
      headers: authHeaders(token),
    }, env);
    expect(res.status).toBe(404);
  });
});

describe("GET /api/profiles/default", () => {
  it("returns 404 when no default set", async () => {
    const app = createApp();
    const res = await app.request("/api/profiles/default", {
      headers: authHeaders(token),
    }, env);
    expect(res.status).toBe(404);
  });

  it("returns the default profile", async () => {
    const app = createApp();
    await app.request("/api/profiles", {
      method: "POST",
      headers: authHeaders(token),
      body: JSON.stringify({ name: "Default", is_default: true }),
    }, env);

    const res = await app.request("/api/profiles/default", {
      headers: authHeaders(token),
    }, env);
    expect(res.status).toBe(200);
    const body = await res.json();
    expect(body.profile.name).toBe("Default");
    expect(body.profile.is_default).toBe(true);
  });
});

describe("POST /api/profiles/:id/default", () => {
  it("sets a profile as default", async () => {
    const app = createApp();
    const createRes = await app.request("/api/profiles", {
      method: "POST",
      headers: authHeaders(token),
      body: JSON.stringify({ name: "MakeDefault" }),
    }, env);
    const { profile } = await createRes.json();

    const res = await app.request(`/api/profiles/${profile.id}/default`, {
      method: "POST",
      headers: authHeaders(token),
    }, env);
    expect(res.status).toBe(200);
    const body = await res.json();
    expect(body.profile.is_default).toBe(true);
  });
});
