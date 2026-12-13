import { beforeEach, describe, expect, it, vi } from "vite-plus/test";
import * as Disconnected from "@t3tools/shared/disconnected";

// t3code-disconnected: retain upstream CDN coverage; the disabled path is tested below.
// oxlint-disable-next-line t3code/no-mock-soup-in-tests -- t3code-disconnected: forces a DISCONNECTED.md gate for upstream's coverage.
vi.mock("@t3tools/shared/disconnected", async (importOriginal) => ({
  ...(await importOriginal<typeof Disconnected>()),
  get ACP_REGISTRY_ENABLED() {
    return true;
  },
}));

import {
  loadCachedAcpRegistryIcon,
  officialAcpRegistryIconUrlForAgentId,
  resolveOfficialAcpRegistryIconUrl,
} from "./AcpRegistryIcon";

describe("ACP Registry icon cache", () => {
  it("t3code-disconnected: does not fetch or open the CDN icon cache", async () => {
    using _gate = vi.spyOn(Disconnected, "ACP_REGISTRY_ENABLED", "get").mockReturnValue(false);
    await expect(
      loadCachedAcpRegistryIcon("https://cdn.agentclientprotocol.com/registry/icons/example.svg"),
    ).rejects.toThrow("disabled");
    expect(fetchIcon).not.toHaveBeenCalled();
    expect(caches.open).not.toHaveBeenCalled();
  });

  const stored = new Map<string, Response>();
  const match = vi.fn(async (url: string) => stored.get(url)?.clone());
  const put = vi.fn(async (url: string, response: Response) => {
    stored.set(url, response.clone());
  });
  const fetchIcon = vi.fn();

  beforeEach(() => {
    stored.clear();
    match.mockClear();
    put.mockClear();
    fetchIcon.mockReset();
    vi.stubGlobal("caches", { open: vi.fn(async () => ({ match, put })) });
    vi.stubGlobal("fetch", fetchIcon);
  });

  it("accepts only credential-free HTTPS URLs on the official CDN", () => {
    expect(
      resolveOfficialAcpRegistryIconUrl(
        "https://cdn.agentclientprotocol.com/registry/icons/gemini.png",
      ),
    ).toBe("https://cdn.agentclientprotocol.com/registry/icons/gemini.png");
    expect(
      resolveOfficialAcpRegistryIconUrl("http://cdn.agentclientprotocol.com/icon.png"),
    ).toBeNull();
    expect(
      resolveOfficialAcpRegistryIconUrl("https://cdn.agentclientprotocol.com.evil/icon.png"),
    ).toBeNull();
    expect(
      resolveOfficialAcpRegistryIconUrl("https://user@cdn.agentclientprotocol.com/icon.png"),
    ).toBeNull();
    expect(
      resolveOfficialAcpRegistryIconUrl("https://cdn.agentclientprotocol.com:8443/icon.png"),
    ).toBeNull();
    expect(officialAcpRegistryIconUrlForAgentId("kilo")).toBe(
      "https://cdn.agentclientprotocol.com/registry/v1/latest/kilo.svg",
    );
    expect(officialAcpRegistryIconUrlForAgentId("../kilo")).toBeNull();
  });
});
