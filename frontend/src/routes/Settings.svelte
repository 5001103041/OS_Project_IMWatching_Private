<script lang="ts">
  import { onMount } from 'svelte';
  import { api } from '../lib/api';
  import { theme, setTheme } from '../lib/themeStore';

  interface Preset {
    id: string;
    label: string;
  }

  const DEFAULT_MODEL = 'gemini-3.5-flash-lite';

  let visionPresets: Preset[] = [
    {
      id: DEFAULT_MODEL,
      label: 'Gemini 3.5 Flash Lite (Google · Nhanh & ổn định · Mặc định)',
    },
    {
      id: 'gemini-4-hydrogen',
      label: 'Gemini 4 Hydrogen (Google · Thế hệ mới)',
    },
  ];
  let chatPresets: Preset[] = [
    {
      id: DEFAULT_MODEL,
      label: 'Gemini 3.5 Flash Lite (Google · Nhanh & ổn định · Mặc định)',
    },
    {
      id: 'gemini-4-hydrogen',
      label: 'Gemini 4 Hydrogen (Google · Thế hệ mới)',
    },
  ];
  let visionModel: string = DEFAULT_MODEL;
  let chatModel: string = DEFAULT_MODEL;

  // Live model discovery
  let liveGemini: string[] = [];
  let discoveryDone = false;
  let discovering = false;

  let loading = true;
  let saving = false;
  let error = '';
  let okMsg = '';

  onMount(async () => {
    await load();
    discover();
  });

  function normalizeModel(id: string | null | undefined, presets: Preset[]): string {
    const trimmed = (id ?? '').trim();
    if (!trimmed) return DEFAULT_MODEL;
    if (presets.some((p) => p.id === trimmed)) return trimmed;
    return DEFAULT_MODEL;
  }

  async function load() {
    loading = true;
    try {
      const res = await api.get<{
        vision_model: string | null;
        chat_model: string | null;
        vision_presets: Preset[];
        chat_presets: Preset[];
      }>('/ai/config');
      if (res.vision_presets && res.vision_presets.length > 0) {
        visionPresets = res.vision_presets;
      }
      if (res.chat_presets && res.chat_presets.length > 0) {
        chatPresets = res.chat_presets;
      }
      visionModel = normalizeModel(res.vision_model, visionPresets);
      chatModel = normalizeModel(res.chat_model, chatPresets);
    } catch (e: any) {
      error = e.message || 'Không tải được cấu hình';
      visionModel = DEFAULT_MODEL;
      chatModel = DEFAULT_MODEL;
    } finally {
      loading = false;
    }
  }

  async function discover() {
    discovering = true;
    try {
      const res = await api.get<{
        gemini: string[];
      }>('/ai/models');
      const presetIds = new Set([...visionPresets, ...chatPresets].map((p) => p.id));
      liveGemini = (res.gemini ?? []).filter((m) => m && !presetIds.has(m));
    } catch {
      // Discovery is best-effort; default preset still works.
    } finally {
      discovering = false;
      discoveryDone = true;
    }
  }

  async function save() {
    saving = true;
    error = '';
    okMsg = '';
    try {
      await api.post('/ai/config', {
        vision_model: visionModel || DEFAULT_MODEL,
        chat_model: chatModel || DEFAULT_MODEL,
      });
      okMsg = 'Đã lưu cấu hình mô hình AI.';
      setTimeout(() => (okMsg = ''), 3000);
    } catch (e: any) {
      error = e.message || 'Lưu thất bại';
    } finally {
      saving = false;
    }
  }
</script>

<div class="settings">
  <h1>Cài đặt</h1>
  <p class="sub">
    Cấu hình mô hình AI Gemini và chế độ giao diện hiển thị của hệ thống. Thay đổi có hiệu lực ngay.
  </p>

  {#if error}<div class="error">{error}</div>{/if}
  {#if okMsg}<div class="ok">{okMsg}</div>{/if}

  <!-- Tùy chọn giao diện Sáng / Tối -->
  <div class="card group">
    <h2>Giao diện hiển thị</h2>
    <p class="hint">
      Chọn chế độ màu phù hợp với môi trường làm việc. Tùy chọn được lưu tự động trên trình duyệt.
    </p>
    <div class="theme-options" role="radiogroup" aria-label="Chế độ giao diện">
      <button
        type="button"
        class="theme-opt"
        class:active={$theme === 'dark'}
        aria-pressed={$theme === 'dark'}
        on:click={() => setTheme('dark')}
      >
        <span class="theme-icon">☾</span>
        <span class="theme-meta">
          <strong>Giao diện Tối</strong>
          <small>Mặc định, dịu mắt khi theo dõi lâu</small>
        </span>
      </button>
      <button
        type="button"
        class="theme-opt"
        class:active={$theme === 'light'}
        aria-pressed={$theme === 'light'}
        on:click={() => setTheme('light')}
      >
        <span class="theme-icon">☀</span>
        <span class="theme-meta">
          <strong>Giao diện Sáng</strong>
          <small>Tương phản rõ khi trình chiếu hoặc nơi nhiều sáng</small>
        </span>
      </button>
    </div>
  </div>

  {#if loading}
    <div class="empty">Đang tải…</div>
  {:else}
    <div class="card group">
      <h2>Mô hình phân tích hình ảnh</h2>
      <p class="hint">
        Nhận diện hành vi và đối tượng từ khung hình video.
        <strong>Mặc định dùng Gemini 3.5 Flash Lite (nhanh, ổn định) hoặc Gemini 4 Hydrogen.</strong>
      </p>
      <select bind:value={visionModel}>
        <optgroup label="Mô hình mặc định">
          {#each visionPresets as p (p.id)}
            <option value={p.id}>{p.label}</option>
          {/each}
        </optgroup>
        {#if liveGemini.length > 0}
          <optgroup label={`Khả dụng từ API (${liveGemini.length})`}>
            {#each liveGemini as m (m)}
              <option value={m}>{m}</option>
            {/each}
          </optgroup>
        {/if}
      </select>
    </div>

    <div class="card group">
      <h2>Mô hình trợ lý đối thoại</h2>
      <p class="hint">
        Tổng hợp nội dung video và trả lời câu hỏi người dùng bằng mô hình Gemini.
      </p>
      <select bind:value={chatModel}>
        <optgroup label="Mô hình mặc định">
          {#each chatPresets as p (p.id)}
            <option value={p.id}>{p.label}</option>
          {/each}
        </optgroup>
        {#if liveGemini.length > 0}
          <optgroup label={`Khả dụng từ API (${liveGemini.length})`}>
            {#each liveGemini as m (m)}
              <option value={m}>{m}</option>
            {/each}
          </optgroup>
        {/if}
      </select>
    </div>

    <div class="actions">
      <button class="primary" on:click={save} disabled={saving}>
        {saving ? 'Đang lưu…' : 'Lưu cấu hình'}
      </button>
      <button on:click={discover} disabled={discovering}>
        {discovering ? 'Đang kiểm tra…' : 'Kiểm tra kết nối mô hình'}
      </button>
    </div>

    {#if discoveryDone && liveGemini.length === 0 && visionPresets.length === 0}
      <div class="empty small">
        Chưa kết nối được API key. Kiểm tra lại <code>AI_API_KEY</code> trong <code>backend/.env</code>.
      </div>
    {/if}
  {/if}
</div>

<style>
  .sub {
    color: var(--text-dim);
    margin-top: -8px;
    margin-bottom: 16px;
  }
  .error {
    background: rgba(231, 76, 60, 0.15);
    color: var(--danger-text);
    padding: 10px 14px;
    border-radius: var(--radius);
    margin-bottom: 12px;
  }
  .ok {
    background: rgba(46, 204, 113, 0.15);
    color: var(--ok-text);
    padding: 10px 14px;
    border-radius: var(--radius);
    margin-bottom: 12px;
  }
  .group {
    margin-bottom: 16px;
  }
  .group h2 {
    margin: 0 0 6px;
    font-size: 17px;
  }
  .hint {
    color: var(--text-dim);
    font-size: 13px;
    margin: 0 0 12px;
  }
  .theme-options {
    display: grid;
    grid-template-columns: repeat(auto-fit, minmax(220px, 280px));
    gap: 12px;
  }
  .theme-opt {
    display: flex;
    align-items: center;
    justify-content: flex-start;
    gap: 12px;
    padding: 12px 14px;
    text-align: left;
    background: var(--panel-card);
    border: 1.5px solid var(--border);
    border-radius: 10px;
    color: var(--text);
  }
  .theme-opt.active {
    border-color: var(--primary);
    box-shadow: 0 0 0 2px rgba(212, 160, 23, 0.25);
  }
  .theme-icon {
    font-size: 20px;
    line-height: 1;
    width: 34px;
    height: 34px;
    border-radius: 8px;
    background: var(--surface-2);
    display: inline-flex;
    align-items: center;
    justify-content: center;
    flex-shrink: 0;
  }
  .theme-meta {
    display: flex;
    flex-direction: column;
    gap: 2px;
  }
  .theme-meta strong {
    font-size: 14px;
    color: var(--text);
  }
  .theme-meta small {
    font-size: 12px;
    font-weight: 400;
    color: var(--text-dim);
  }
  select {
    max-width: 520px;
  }
  .actions {
    display: flex;
    gap: 10px;
  }
  .empty.small {
    padding: 16px;
    font-size: 14px;
  }
  code {
    background: var(--surface-2);
    padding: 1px 6px;
    border-radius: 4px;
  }
</style>
