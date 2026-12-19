<script lang="ts">
  import { onMount, onDestroy } from 'svelte';
  import { api } from '../lib/api';

  export let onOpen: (videoId: string) => void;
  export let onUploadClick: (() => void) | undefined = undefined;

  interface Video {
    id: string;
    original_filename: string;
    final_filename: string;
    mime_type: string;
    duration_secs: number | null;
    status: string;
    created_at: string;
    file_size_bytes: number | null;
  }

  const MIN_FPS = 1;
  const MAX_FPS = 60;

  let videos: Video[] = [];
  let loading = true;
  let error = '';
  let pollTimer: number | null = null;
  let openMenuVideoId: string | null = null;
  let customFpsInput = '';
  let customFpsError = '';
  let submittingVideoId: string | null = null;

  onMount(async () => {
    await load();
    pollTimer = window.setInterval(async () => {
      if (videos.some((v) => v.status !== 'completed' && v.status !== 'failed')) {
        await load();
      }
    }, 3000);
  });

  onDestroy(() => {
    if (pollTimer) clearInterval(pollTimer);
  });

  async function load() {
    try {
      const res = await api.get<{ videos: Video[] }>('/videos');
      videos = res.videos;
    } catch (e: any) {
      error = e.message || 'Không tải được danh sách video';
    } finally {
      loading = false;
    }
  }

  function toggleFpsMenu(videoId: string) {
    if (openMenuVideoId === videoId) {
      closeFpsMenu();
    } else {
      openMenuVideoId = videoId;
      customFpsInput = '';
      customFpsError = '';
    }
  }

  function closeFpsMenu() {
    openMenuVideoId = null;
    customFpsError = '';
  }

  function handleWindowClick(e: MouseEvent) {
    if (!openMenuVideoId) return;
    const target = e.target as HTMLElement | null;
    if (!target?.closest('.analyze-popover-scope')) {
      closeFpsMenu();
    }
  }

  function handleWindowKeydown(e: KeyboardEvent) {
    if (e.key === 'Escape' && openMenuVideoId) {
      closeFpsMenu();
    }
  }

  async function analyze(v: Video, fps: number) {
    if (!Number.isFinite(fps) || fps < MIN_FPS || fps > MAX_FPS) {
      customFpsError = `Vui lòng nhập số từ ${MIN_FPS} đến ${MAX_FPS} FPS`;
      return;
    }
    error = '';
    customFpsError = '';
    submittingVideoId = v.id;
    try {
      await api.post(`/videos/${v.id}/process`, { fps });
      closeFpsMenu();
      await load();
    } catch (e: any) {
      error = e.message || 'Không kích hoạt được phân tích';
    } finally {
      submittingVideoId = null;
    }
  }

  function submitCustomFps(v: Video) {
    const raw = String(customFpsInput ?? '').trim();
    if (!raw) {
      customFpsError = `Vui lòng nhập số từ ${MIN_FPS} đến ${MAX_FPS} FPS`;
      return;
    }
    const parsed = Number(raw);
    if (!Number.isFinite(parsed) || parsed < MIN_FPS || parsed > MAX_FPS) {
      customFpsError = `FPS hợp lệ phải từ ${MIN_FPS} đến ${MAX_FPS}`;
      return;
    }
    analyze(v, parsed);
  }

  async function remove(v: Video) {
    if (!confirm(`Xóa video "${v.final_filename || v.original_filename}"?`)) return;
    error = '';
    try {
      await api.del(`/videos/${v.id}`);
      await load();
    } catch (e: any) {
      error = e.message || 'Không xóa được video';
    }
  }

  async function importLibrary() {
    error = '';
    try {
      const res = await api.post<{ imported: number; message?: string }>(
        '/videos/import-library'
      );
      if (res.imported > 0) {
        await load();
        alert(`Đã nhập ${res.imported} video mẫu vào thư viện.`);
      } else {
        alert(res.message || 'Không có video mới để nhập.');
      }
    } catch (e: any) {
      error = e.message || 'Không nhập được thư viện';
    }
  }

  function fmtSize(bytes: number | null): string {
    if (!bytes) return '—';
    if (bytes > 1024 * 1024) return `${(bytes / 1024 / 1024).toFixed(1)} MB`;
    return `${(bytes / 1024).toFixed(1)} KB`;
  }

  function statusLabel(s: string): string {
    const map: Record<string, string> = {
      uploaded: 'Đã tải lên',
      transcoding: 'Đang chuyển đổi',
      extracting: 'Đang cắt frame',
      analyzing: 'Đang phân tích AI',
      completed: 'Hoàn tất',
      failed: 'Lỗi',
    };
    return map[s] ?? s;
  }
</script>

<svelte:window on:click={handleWindowClick} on:keydown={handleWindowKeydown} />

<div class="library">
  <div class="head">
    <h1>Thư viện video</h1>
    <span class="count">{videos.length} video</span>
    <div class="head-actions">
      {#if onUploadClick}
        <button class="upload-head-btn" on:click={onUploadClick}>Thêm video mới</button>
      {/if}
      <button class="import-btn" on:click={importLibrary}>Nhập video mẫu</button>
    </div>
  </div>

  {#if error}<div class="error">{error}</div>{/if}

  {#if loading}
    <div class="empty">Đang tải…</div>
  {:else if videos.length === 0}
    <div class="empty">
      Chưa có video nào. Nhấn <strong>Nhập video mẫu</strong> hoặc vào mục
      <strong>Thêm video</strong> để tải lên hoặc quay video mới.
    </div>
  {:else}
    <div class="grid">
      {#each videos as v (v.id)}
        <div class="card video-card" class:menu-open={openMenuVideoId === v.id}>
          <button class="thumb" on:click={() => onOpen(v.id)}>Xem video</button>
          <div class="meta">
            <div class="name" title={v.final_filename || v.original_filename}>
              {v.final_filename || v.original_filename}
            </div>
            <div class="info">
              <span class="badge {v.status === 'completed' ? 'normal' : ''}">
                {statusLabel(v.status)}
              </span>
              <span>{fmtSize(v.file_size_bytes)}</span>
              <span>{v.duration_secs ? `${Math.round(v.duration_secs)} giây` : ''}</span>
            </div>
            <div class="actions analyze-popover-scope">
              <button type="button" on:click={() => onOpen(v.id)}>Xem</button>
              {#if v.status === 'uploaded' || v.status === 'failed' || v.status === 'completed'}
                <button
                  type="button"
                  class="analyze-btn"
                  class:open={openMenuVideoId === v.id}
                  aria-expanded={openMenuVideoId === v.id}
                  aria-haspopup="true"
                  disabled={submittingVideoId === v.id}
                  on:click={() => toggleFpsMenu(v.id)}
                >
                  <span>{v.status === 'completed' ? 'Phân tích lại' : 'Phân tích'}</span>
                  <span class="caret" aria-hidden="true">▾</span>
                </button>
              {/if}
              <button type="button" class="danger-text" on:click={() => remove(v)}>Xóa</button>

              {#if openMenuVideoId === v.id}
                <div class="fps-popover" role="dialog" aria-label="Chọn FPS phân tích">
                  <div class="fps-head">Chọn FPS phân tích</div>
                  <div class="fps-presets">
                    <button
                      type="button"
                      class="fps-opt"
                      disabled={submittingVideoId === v.id}
                      on:click={() => analyze(v, 2)}
                    >
                      <span class="fps-val">2 FPS</span>
                      <span class="fps-hint">Nhanh</span>
                    </button>
                    <button
                      type="button"
                      class="fps-opt"
                      disabled={submittingVideoId === v.id}
                      on:click={() => analyze(v, 15)}
                    >
                      <span class="fps-val">15 FPS</span>
                      <span class="fps-hint">Cân bằng</span>
                    </button>
                    <button
                      type="button"
                      class="fps-opt"
                      disabled={submittingVideoId === v.id}
                      on:click={() => analyze(v, 30)}
                    >
                      <span class="fps-val">30 FPS</span>
                      <span class="fps-hint">Chi tiết</span>
                    </button>
                  </div>
                  <form class="fps-custom" novalidate on:submit|preventDefault={() => submitCustomFps(v)}>
                    <label class="fps-custom-lbl" for="fps-input-{v.id}">
                      Tùy chọn ({MIN_FPS}–{MAX_FPS} FPS)
                    </label>
                    <div class="fps-custom-row">
                      <input
                        id="fps-input-{v.id}"
                        type="number"
                        min={MIN_FPS}
                        max={MAX_FPS}
                        step="1"
                        inputmode="decimal"
                        placeholder="Nhập x ({MIN_FPS}–{MAX_FPS})"
                        bind:value={customFpsInput}
                        on:input={() => (customFpsError = '')}
                      />
                      <button type="submit" class="fps-go-btn" disabled={submittingVideoId === v.id}>
                        Chạy
                      </button>
                    </div>
                    {#if customFpsError}
                      <div class="fps-err">{customFpsError}</div>
                    {/if}
                  </form>
                </div>
              {/if}
            </div>
          </div>
        </div>
      {/each}
    </div>
  {/if}
</div>

<style>
  .head {
    display: flex;
    align-items: baseline;
    gap: 12px;
    margin-bottom: 16px;
  }
  .count {
    color: var(--text-dim);
    font-size: 13px;
  }
  .head-actions {
    margin-left: auto;
    display: flex;
    gap: 8px;
  }
  .upload-head-btn {
    background: #2563eb;
    border-color: #2563eb;
    color: #ffffff;
    font-weight: 600;
  }
  .upload-head-btn:hover {
    background: #1d4ed8;
  }
  .import-btn {
    background: var(--primary);
    border-color: var(--primary);
    color: #1a1205;
    font-weight: 600;
  }
  .error {
    background: rgba(231, 76, 60, 0.15);
    color: var(--danger-text);
    padding: 10px 14px;
    border-radius: var(--radius);
    margin-bottom: 12px;
  }
  .grid {
    display: grid;
    grid-template-columns: repeat(auto-fill, minmax(240px, 1fr));
    gap: 16px;
  }
  .video-card {
    padding: 0;
    overflow: visible;
    position: relative;
    display: flex;
    flex-direction: column;
    background: var(--surface);
  }
  .video-card.menu-open {
    z-index: 30;
  }
  .thumb {
    height: 120px;
    display: flex;
    align-items: center;
    justify-content: center;
    font-size: 14px;
    font-weight: 600;
    color: var(--text-dim);
    background: var(--panel-sub);
    border: none;
    border-bottom: 1px solid var(--border);
    border-radius: var(--radius) var(--radius) 0 0;
    width: 100%;
    cursor: pointer;
  }
  .thumb:hover {
    background: var(--panel-card);
    color: var(--accent-blue);
  }
  .meta {
    padding: 12px;
    display: flex;
    flex-direction: column;
    gap: 8px;
  }
  .name {
    font-weight: 600;
    font-size: 14px;
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }
  .info {
    display: flex;
    align-items: center;
    gap: 10px;
    color: var(--text-dim);
    font-size: 12px;
    flex-wrap: wrap;
  }
  .actions {
    position: relative;
    display: flex;
    gap: 8px;
    margin-top: 4px;
    flex-wrap: wrap;
  }
  .actions button {
    font-size: 13px;
    padding: 5px 10px;
  }
  .analyze-btn {
    display: inline-flex;
    align-items: center;
    gap: 5px;
    background: rgba(37, 99, 235, 0.14);
    border-color: rgba(59, 130, 246, 0.45);
    color: var(--accent-blue);
  }
  .analyze-btn:hover,
  .analyze-btn.open {
    background: #2563eb;
    border-color: #2563eb;
    color: #ffffff;
  }
  .analyze-btn .caret {
    font-size: 11px;
    transition: transform 0.15s ease;
  }
  .analyze-btn.open .caret {
    transform: rotate(180deg);
  }
  .fps-popover {
    position: absolute;
    top: calc(100% + 6px);
    left: 0;
    right: 0;
    z-index: 40;
    background: var(--panel-bg);
    border: 1px solid rgba(59, 130, 246, 0.45);
    border-radius: 10px;
    padding: 10px;
    box-shadow: var(--shadow-pop);
    display: flex;
    flex-direction: column;
    gap: 8px;
  }
  .fps-head {
    font-size: 11px;
    font-weight: 700;
    text-transform: uppercase;
    letter-spacing: 0.4px;
    color: var(--text-muted);
  }
  .fps-presets {
    display: grid;
    grid-template-columns: repeat(3, minmax(0, 1fr));
    gap: 5px;
  }
  .fps-opt {
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 2px;
    padding: 7px 4px;
    background: var(--panel-deep);
    border: 1px solid var(--border);
    border-radius: 7px;
    color: var(--text-title);
    cursor: pointer;
    white-space: nowrap;
    transition: border-color 0.15s ease, background 0.15s ease;
  }
  .fps-opt:hover {
    background: rgba(37, 99, 235, 0.18);
    border-color: #3b82f6;
  }
  .fps-val {
    font-size: 12.5px;
    font-weight: 700;
    color: var(--text-strong);
  }
  .fps-hint {
    font-size: 10px;
    color: var(--text-muted);
  }
  .fps-custom {
    display: flex;
    flex-direction: column;
    gap: 5px;
    padding-top: 8px;
    border-top: 1px solid var(--subtle-border);
  }
  .fps-custom-lbl {
    font-size: 11px;
    color: var(--text-soft);
    font-weight: 500;
  }
  .fps-custom-row {
    display: flex;
    gap: 6px;
    align-items: stretch;
  }
  .fps-custom-row input {
    flex: 1;
    min-width: 0;
    padding: 5px 8px;
    font-size: 12px;
    background: var(--panel-deep);
    border: 1px solid var(--border);
    border-radius: 6px;
    color: var(--text-strong);
  }
  .fps-custom-row input:focus {
    outline: none;
    border-color: #3b82f6;
  }
  .fps-go-btn {
    padding: 5px 10px;
    font-size: 12px;
    font-weight: 600;
    background: #2563eb;
    border-color: #2563eb;
    color: #ffffff;
    white-space: nowrap;
  }
  .fps-go-btn:hover {
    background: #1d4ed8;
  }
  .fps-err {
    font-size: 11px;
    color: var(--danger-text);
    line-height: 1.35;
  }
  .danger-text {
    background: transparent;
    border-color: rgba(231, 76, 60, 0.4);
    color: var(--danger-text);
  }
  .danger-text:hover {
    border-color: var(--danger);
    background: rgba(231, 76, 60, 0.12);
  }
</style>
