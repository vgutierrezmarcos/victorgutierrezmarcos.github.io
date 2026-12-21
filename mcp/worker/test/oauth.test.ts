/// <reference types="@cloudflare/vitest-pool-workers/types" />
import { SELF } from 'cloudflare:test';
import { describe, expect, it } from 'vitest';

const origen = 'https://mcp.victorgutierrezmarcos.es';

describe('Registro OAuth del conector', () => {
  it('anuncia tanto CIMD como registro dinámico y mantiene PKCE S256', async () => {
    const r = await SELF.fetch(`${origen}/.well-known/oauth-authorization-server`);
    expect(r.status).toBe(200);
    expect(await r.json()).toMatchObject({
      issuer: origen,
      client_id_metadata_document_supported: true,
      registration_endpoint: `${origen}/oauth/register`,
      code_challenge_methods_supported: ['S256'],
      token_endpoint_auth_methods_supported: expect.arrayContaining(['none', 'private_key_jwt']),
    });
  });

  it('sigue aceptando el registro dinámico de clientes públicos', async () => {
    const r = await SELF.fetch(`${origen}/oauth/register`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        client_name: 'Prueba ChatGPT',
        redirect_uris: ['https://chatgpt.com/connector_platform_oauth_redirect'],
        grant_types: ['authorization_code', 'refresh_token'],
        response_types: ['code'],
        token_endpoint_auth_method: 'none',
      }),
    });
    expect(r.status).toBe(201);
    expect(await r.json()).toMatchObject({ client_id: expect.any(String), token_endpoint_auth_method: 'none' });
  });
});
