<script lang="ts">
  import { onMount, onDestroy, tick } from 'svelte';
  import { Chart, registerables } from 'chart.js';
  import { api } from '../lib/api';
  import { theme } from '../lib/themeStore';

  Chart.register(...registerables);

  type ViewMode = 'user' | 'engineer';
  let viewMode: ViewMode = 'user';

  interface CpuInfo {
    model_name: string;
    logical_cores: number;
    physical_cores: number;
    global_usage_percent: number;
    backend_process_usage_percent: number;
    child_processes_usage_percent?: number;
    app_total_usage_percent?: number;
  }

  interface RamInfo {
    total_bytes: number;
    used_bytes: number;
    free_bytes: number;
    used_percent: number;
    total_gb: number;
    used_gb: number;
    free_gb: number;
    pagefile_total_gb: number;
    pagefile_free_gb: number;
  }

  interface DiskInfo {
    mount_point: string;
    file_system: string;
    total_gb: number;
    free_gb: number;
    used_gb: number;
    used_percent: number;
  }

  interface OsInfo {
    os_name: string;
    os_version: string;
    kernel_build: string;
    hostname: string;
    uptime_secs: number;
    uptime_formatted: string;
    architecture: string;
  }

  interface NetworkInfo {
    primary_interface_name: string;
    interface_type: string;
    estimated_speed_mbps: number;
    rx_mb_per_sec: number;
    tx_mb_per_sec: number;
  }

  interface MetricSample {
    timestamp_unix_secs: number;
    timestamp_unix_ms?: number;
    time_label: string;
    cpu_percent: number;
    backend_cpu_percent: number;
    child_cpu_percent?: number;
    app_cpu_percent?: number;
    ram_percent: number;
    ram_used_mb: number;
    disk_percent: number;
    network_rx_mb_s: number;
    network_tx_mb_s: number;
    phase_stage?: number;
    phase_sub_stage?: string;
    phase_label?: string;
    active_program?: string | null;
  }

  interface HardwareTelemetry {
    cpu: CpuInfo;
    ram: RamInfo;
    disks: DiskInfo[];
    os: OsInfo;
    network: NetworkInfo;
    history: MetricSample[];
  }

  interface PcbEntry {
    record_id: number;
    os_pid: number;
    program: string;
    target: string;
    state: string;
    exit_code: number | null;
    started_at_unix_ms: number;
    duration_ms: number | null;
    cpu_time_ms?: number | null;
    cpu_usage_percent?: number | null;
  }

  interface PhaseEvent {
    event_id: number;
    stage: number;
    sub_stage: string;
    name: string;
    program: string | null;
    os_pid: number | null;
    status: string;
    started_at_unix_ms: number;
    ended_at_unix_ms: number | null;
    duration_ms: number | null;
    peak_cpu_percent: number | null;
  }

  interface OsTelemetry {
    server_pid: number;
    os_name: string;
    arch: string;
    cpu_cores: number;
    uptime_secs: number;
    shutdown_requested: boolean;
    current_phase: {
      stage: number;
      name: string;
      description: string;
      cpu_workload_type: string;
    };
    phase_history?: PhaseEvent[];
    synchronization: {
      max_pipeline_permits: number;
      available_pipeline_permits: number;
      active_pipelines: number;
      max_subprocess_permits: number;
      available_subprocess_permits: number;
      active_subprocesses: number;
      mutex_acquisitions: number;
      lock_ordering_policy: string;
    };
    scheduler: {
      total_jobs_submitted: number;
      queued_jobs: number;
      running_jobs: number;
      completed_jobs: number;
      failed_jobs: number;
      avg_waiting_time_ms: number;
      avg_turnaround_time_ms: number;
      recent_jobs: any[];
    };
    process_table: {
      total_spawned_processes: number;
      active_child_processes: PcbEntry[];
      reaped_processes_count: number;
      zombie_processes_count: number;
      recent_pcb_history: PcbEntry[];
    };
  }

  const PIPELINE_STAGES = [
    { sub: '1', short: 'GĐ 1', title: 'Khởi động (Idle)' },
    { sub: '2.1', short: 'GĐ 2.1', title: 'Đọc metadata (ffprobe)' },
    { sub: '2.2', short: 'GĐ 2.2', title: 'Chuyển mã (ffmpeg)' },
    { sub: '2.3', short: 'GĐ 2.3', title: 'Cắt khung hình (ffmpeg)' },
    { sub: '2.4', short: 'GĐ 2.4', title: 'Phân tích AI Vision' },
    { sub: '3', short: 'GĐ 3', title: 'Thu hồi & Idle' },
  ] as const;

  let hw: HardwareTelemetry | null = null;
  let osData: OsTelemetry | null = null;
  let loading = true;
  let error = '';
  let pollInterval: number | null = null;

  let streamCanvas: HTMLCanvasElement | undefined;
  let streamChart: Chart | null = null;
  let latestHistory: MetricSample[] = [];

  function restartPolling() {
    if (pollInterval) clearInterval(pollInterval);
    const intervalMs = viewMode === 'engineer' ? 600 : 1200;
    pollInterval = window.setInterval(fetchMetrics, intervalMs);
  }

  onMount(() => {
    fetchMetrics();
    restartPolling();
  });

  onDestroy(() => {
    if (pollInterval) clearInterval(pollInterval);
    if (streamChart) {
      streamChart.destroy();
      streamChart = null;
    }
  });

  async function fetchMetrics() {
    try {
      const [hwRes, osRes] = await Promise.all([
        api.get<HardwareTelemetry>('/system/hardware'),
        api.get<OsTelemetry>('/os/metrics'),
      ]);
      hw = hwRes;
      osData = osRes;
      loading = false;
      await tick();
      if (viewMode === 'engineer') {
        updateWaveChart();
      }
    } catch (e: any) {
      error = e?.message || 'Không thể lấy dữ liệu phần cứng';
      loading = false;
    }
  }

  function setViewMode(mode: ViewMode) {
    if (mode === viewMode) return;
    if (viewMode === 'engineer' && streamChart) {
      streamChart.destroy();
      streamChart = null;
    }
    viewMode = mode;
    restartPolling();
    if (mode === 'engineer') {
      tick().then(() => {
        updateWaveChart();
        fetchMetrics();
      });
    }
  }

  function getPhaseBandStyle(sub: string): { fill: string; text: string; tag: string } {
    switch (sub) {
      case '2.1':
        return { fill: 'rgba(6, 182, 212, 0.14)', text: '#22d3ee', tag: '2.1 ffprobe' };
      case '2.2':
        return { fill: 'rgba(239, 68, 68, 0.16)', text: '#f87171', tag: '2.2 transcode' };
      case '2.3':
        return { fill: 'rgba(245, 158, 11, 0.15)', text: '#fbbf24', tag: '2.3 extract' };
      case '2.4':
        return { fill: 'rgba(168, 85, 247, 0.12)', text: '#c084fc', tag: '2.4 AI' };
      case '3':
        return { fill: 'rgba(34, 197, 94, 0.06)', text: '#4ade80', tag: 'GĐ 3' };
      default:
        return { fill: 'rgba(148, 163, 184, 0.05)', text: '#94a3b8', tag: 'GĐ 1' };
    }
  }

  const phaseBandsPlugin = {
    id: 'phaseBands',
    beforeDatasetsDraw(chart: Chart) {
      const { ctx, chartArea, scales } = chart;
      if (!chartArea || !scales.x || latestHistory.length === 0) return;

      const bands: Array<{
        sub: string;
        xStart: number;
        xEnd: number;
        width: number;
        style: { fill: string; text: string; tag: string };
      }> = [];

      let runStart = 0;
      while (runStart < latestHistory.length) {
        const sub = latestHistory[runStart].phase_sub_stage || '1';
        let runEnd = runStart;
        while (
          runEnd + 1 < latestHistory.length &&
          (latestHistory[runEnd + 1].phase_sub_stage || '1') === sub
        ) {
          runEnd++;
        }

        const xStart =
          runStart === 0
            ? chartArea.left
            : (scales.x.getPixelForValue(runStart - 1) + scales.x.getPixelForValue(runStart)) / 2;
        const xEnd =
          runEnd === latestHistory.length - 1
            ? chartArea.right
            : (scales.x.getPixelForValue(runEnd) + scales.x.getPixelForValue(runEnd + 1)) / 2;
        const width = Math.max(2, xEnd - xStart);
        bands.push({ sub, xStart, xEnd, width, style: getPhaseBandStyle(sub) });
        runStart = runEnd + 1;
      }

      ctx.save();
      ctx.beginPath();
      ctx.rect(
        chartArea.left,
        chartArea.top,
        chartArea.right - chartArea.left,
        chartArea.bottom - chartArea.top
      );
      ctx.clip();

      // Pass 1: Vẽ dải nền màu cho từng giai đoạn
      for (const b of bands) {
        ctx.fillStyle = b.style.fill;
        ctx.fillRect(b.xStart, chartArea.top, b.width, chartArea.bottom - chartArea.top);
      }

      // Pass 2: Vẽ nhãn giai đoạn có chống đè giữa nhiều hàng (lanes)
      ctx.font = '600 10px ui-monospace, SFMono-Regular, Menlo, monospace';
      ctx.textAlign = 'left';
      ctx.textBaseline = 'alphabetic';

      const laneRight = [chartArea.left - 8, chartArea.left - 8, chartArea.left - 8];
      const boxH = 14;
      const laneGap = 3;

      for (const b of bands) {
        if (b.width < 26 && !b.sub.startsWith('2.')) continue;

        const tw = ctx.measureText(b.style.tag).width;
        const boxW = tw + 8;
        const baseX = Math.max(chartArea.left + 2, b.xStart + 3);
        const maxChartX = chartArea.right - boxW - 2;
        if (maxChartX < chartArea.left) continue;

        let chosenLane = -1;
        let chosenX = baseX;

        for (let lane = 0; lane < laneRight.length; lane++) {
          const minX = laneRight[lane] + 6;
          if (baseX >= minX && baseX <= maxChartX) {
            chosenLane = lane;
            chosenX = baseX;
            break;
          }
          // Nếu dải giai đoạn đủ rộng, dịch nhẹ sang phải trong chính dải đó để ở ngay hàng trên
          const shiftedX = Math.max(baseX, minX);
          if (shiftedX + boxW <= b.xEnd - 3 && shiftedX <= maxChartX) {
            chosenLane = lane;
            chosenX = shiftedX;
            break;
          }
        }

        if (chosenLane === -1) continue;

        const boxY = chartArea.top + 3 + chosenLane * (boxH + laneGap);
        const isLightTheme = document.documentElement.getAttribute('data-theme') === 'light';
        ctx.fillStyle = isLightTheme ? 'rgba(255, 255, 255, 0.92)' : 'rgba(15, 23, 42, 0.78)';
        ctx.fillRect(chosenX, boxY, boxW, boxH);

        ctx.fillStyle = isLightTheme ? '#0f172a' : b.style.text;
        ctx.fillText(b.style.tag, chosenX + 4, boxY + 10);
        laneRight[chosenLane] = chosenX + boxW;
      }

      ctx.restore();
    },
  };

  function updateWaveChart() {
    if (!streamCanvas || !hw || !hw.history || hw.history.length === 0) return;

    latestHistory = hw.history;
    const labels = hw.history.map((h) => h.time_label);
    const appCpuData = hw.history.map((h) => h.app_cpu_percent ?? h.backend_cpu_percent);
    const sysCpuData = hw.history.map((h) => h.cpu_percent);
    const ramData = hw.history.map((h) => h.ram_percent);
    const pointRadii = hw.history.map((h) =>
      h.phase_sub_stage && ['2.1', '2.2', '2.3'].includes(h.phase_sub_stage) ? 3 : 0
    );

    if (streamChart) {
      streamChart.data.labels = labels;
      streamChart.data.datasets[0].data = appCpuData;
      (streamChart.data.datasets[0] as any).pointRadius = pointRadii;
      streamChart.data.datasets[1].data = sysCpuData;
      if (streamChart.data.datasets[2]) {
        streamChart.data.datasets[2].data = ramData;
      }
      streamChart.update('none');
      return;
    }

    const isLight = $theme === 'light';
    const ctx = streamCanvas.getContext('2d');
    if (!ctx) return;

    const datasets: any[] = [
      {
        label: 'CPU ứng dụng + tiến trình con (ffprobe/ffmpeg) (%)',
        data: appCpuData,
        borderColor: '#f97316',
        backgroundColor: 'rgba(249, 115, 22, 0.2)',
        tension: 0.25,
        fill: true,
        borderWidth: 2.5,
        pointRadius: pointRadii,
        pointBackgroundColor: '#fdba74',
        pointBorderColor: '#f97316',
      },
      {
        label: 'CPU tổng hệ thống (%)',
        data: sysCpuData,
        borderColor: isLight ? '#0284c7' : '#38bdf8',
        backgroundColor: 'rgba(56, 189, 248, 0.06)',
        tension: 0.25,
        fill: false,
        borderWidth: 1.6,
        pointRadius: 0,
      },
      {
        label: 'Bộ nhớ RAM (%)',
        data: ramData,
        borderColor: '#a855f7',
        backgroundColor: 'transparent',
        borderDash: [4, 4],
        tension: 0.25,
        fill: false,
        borderWidth: 1.5,
        pointRadius: 0,
      },
    ];

    streamChart = new Chart(ctx, {
      type: 'line',
      data: {
        labels,
        datasets,
      },
      plugins: [phaseBandsPlugin],
      options: {
        responsive: true,
        maintainAspectRatio: false,
        animation: false,
        interaction: {
          mode: 'index',
          intersect: false,
        },
        scales: {
          y: {
            min: 0,
            max: 100,
            grid: { color: isLight ? 'rgba(15, 23, 42, 0.08)' : 'rgba(255, 255, 255, 0.07)' },
            ticks: { color: isLight ? '#475569' : '#94a3b8', callback: (v) => `${v}%` },
          },
          x: {
            grid: { display: false },
            ticks: { color: isLight ? '#475569' : '#94a3b8', maxTicksLimit: 10 },
          },
        },
        plugins: {
          legend: {
            labels: { color: isLight ? '#334155' : '#cbd5e1', font: { size: 12 } },
          },
          tooltip: {
            callbacks: {
              afterBody: (items) => {
                const idx = items[0]?.dataIndex;
                if (idx == null || !latestHistory[idx]) return [];
                const s = latestHistory[idx];
                const lines = [`Giai đoạn: ${s.phase_label || 'GĐ 1: Khởi động'}`];
                if (s.active_program) {
                  lines.push(`Tiến trình hoạt động: ${s.active_program}`);
                }
                if (typeof s.child_cpu_percent === 'number' && s.child_cpu_percent > 0) {
                  lines.push(`Riêng tiến trình con (ffprobe/ffmpeg): ${s.child_cpu_percent}%`);
                }
                return lines;
              },
            },
          },
        },
      },
    });
  }

  $: if ($theme && viewMode === 'engineer' && streamChart) {
    streamChart.destroy();
    streamChart = null;
    updateWaveChart();
  }

  function getLatestStageEvent(subStage: string): PhaseEvent | null {
    const list = osData?.phase_history || [];
    return list.find((e) => e.sub_stage === subStage) || null;
  }

  function formatDuration(ms: number | null | undefined): string {
    if (ms == null) return '—';
    if (ms < 1000) return `${ms} ms`;
    return `${(ms / 1000).toFixed(2)} s`;
  }

  function getStatusColor(pct: number): string {
    if (pct < 65) return '#22c55e'; // Xanh lá - Tốt
    if (pct < 85) return '#eab308'; // Vàng - Vừa
    return '#ef4444'; // Đỏ - Quá tải
  }

  function formatPhaseName(name: string): string {
    if (!name) return 'Giai đoạn 1: Khởi động hệ thống';
    const n = name.toLowerCase();
    if (n.includes('phase 3') || n.includes('post-processing') || n.includes('giai đoạn 3') || n.includes('hậu kỳ') || n.includes('nghỉ sau')) {
      return 'Giai đoạn 3: Hoàn tất xử lý hậu kỳ';
    }
    if (n.includes('teardown') || n.includes('shutdown') || n.includes('tắt máy')) {
      return 'Giai đoạn 3: Giải phóng tài nguyên';
    }
    if (n.includes('2.2') || n.includes('transcoding') || n.includes('chuyển mã')) {
      return 'Giai đoạn 2.2: Chuyển mã video (ffmpeg)';
    }
    if (n.includes('2.3') || n.includes('extraction') || n.includes('trích xuất')) {
      return 'Giai đoạn 2.3: Trích xuất khung hình (ffmpeg)';
    }
    if (n.includes('2.1') || n.includes('metadata') || n.includes('probing') || n.includes('đọc thông tin')) {
      return 'Giai đoạn 2.1: Đọc thông tin video (ffprobe)';
    }
    if (n.includes('2.4') || n.includes('vision') || n.includes('detection') || n.includes('phân tích')) {
      return 'Giai đoạn 2.4: Phân tích hình ảnh AI';
    }
    if (n.includes('phase 2') || n.includes('giai đoạn 2')) {
      return 'Giai đoạn 2: Xử lý video';
    }
    if (n.includes('phase 1') || n.includes('startup') || n.includes('idle') || n.includes('giai đoạn 1') || n.includes('khởi động')) {
      return 'Giai đoạn 1: Khởi động hệ thống';
    }
    return name;
  }

  function formatLockPolicyList(policy: string): string[] {
    if (!policy) return [
      'Level 1: pipeline_semaphore',
      'Level 2: subprocess_semaphore',
      'Level 3: critical_section (Mutex)'
    ];
    return policy
      .split(/->|,/)
      .map((s) => s.trim())
      .filter(Boolean);
  }
</script>

<div class="monitor-page">
  <!-- Header & View Mode Switcher -->
  <div class="page-header">
    <div class="titles">
      <h1>Tài nguyên và hệ điều hành</h1>
      <p class="subtitle">
        Thu thập dữ liệu trực tiếp từ nhân hệ điều hành theo thời gian thực.
      </p>
    </div>

    <!-- Toggle 2 chế độ: Người dùng vs Kỹ thuật viên -->
    <div class="mode-switcher">
      <button
        type="button"
        class="switch-btn"
        class:active={viewMode === 'user'}
        on:click={() => setViewMode('user')}
      >
        Chế độ người dùng
      </button>
      <button
        type="button"
        class="switch-btn"
        class:active={viewMode === 'engineer'}
        on:click={() => setViewMode('engineer')}
      >
        Chế độ kỹ thuật
      </button>
    </div>
  </div>

  {#if loading}
    <div class="loading-box">Đang kết nối tới nhân hệ điều hành...</div>
  {:else if error}
    <div class="error-box">{error}</div>
  {:else if hw && osData}
    <!-- ========================================================================= -->
    <!-- CHẾ ĐỘ 1: DÀNH CHO NGƯỜI DÙNG PHỔ THÔNG (USER MODE) -->
    <!-- ========================================================================= -->
    {#if viewMode === 'user'}
      <div class="user-view animate-fade">
        <!-- 4 Thẻ đồng hồ tròn trực quan -->
        <div class="gauges-grid">
          <!-- CPU Card -->
          <div class="gauge-card">
            <div class="card-top">
              <span class="name">CPU</span>
            </div>
            <div class="radial-wrap">
              <div
                class="radial-ring"
                style="--pct: {hw.cpu.global_usage_percent}%; --color: {getStatusColor(
                  hw.cpu.global_usage_percent
                )};"
              >
                <div class="inner-circle">
                  <span class="val">{hw.cpu.global_usage_percent}%</span>
                  <span class="lbl">Mức sử dụng hiện tại</span>
                </div>
              </div>
            </div>
            <div class="card-bot">
              <div class="item">
                <span class="k">Model:</span>
                <span class="v" title={hw.cpu.model_name}>{hw.cpu.model_name}</span>
              </div>
              <div class="item">
                <span class="k">Cấu hình:</span>
                <span class="v">{hw.cpu.logical_cores} luồng ({hw.cpu.physical_cores} nhân)</span>
              </div>
            </div>
          </div>

          <!-- RAM Card -->
          <div class="gauge-card">
            <div class="card-top">
              <span class="name">RAM</span>
            </div>
            <div class="radial-wrap">
              <div
                class="radial-ring"
                style="--pct: {hw.ram.used_percent}%; --color: {getStatusColor(hw.ram.used_percent)};"
              >
                <div class="inner-circle">
                  <span class="val">{hw.ram.used_percent}%</span>
                  <span class="lbl">Đã sử dụng</span>
                </div>
              </div>
            </div>
            <div class="card-bot">
              <div class="item">
                <span class="k">Đang dùng:</span>
                <span class="v highlight">{hw.ram.used_gb} GB / {hw.ram.total_gb} GB</span>
              </div>
              <div class="item">
                <span class="k">Khả dụng:</span>
                <span class="v green-text">{hw.ram.free_gb} GB</span>
              </div>
            </div>
          </div>

          <!-- Ổ đĩa Card -->
          <div class="gauge-card">
            <div class="card-top">
              <span class="name">Ổ đĩa hệ thống (C:)</span>
            </div>
            <div class="radial-wrap">
              <div
                class="radial-ring"
                style="--pct: {hw.disks[0]?.used_percent || 0}%; --color: {getStatusColor(
                  hw.disks[0]?.used_percent || 0
                )};"
              >
                <div class="inner-circle">
                  <span class="val">{hw.disks[0]?.used_percent || 0}%</span>
                  <span class="lbl">Đã sử dụng</span>
                </div>
              </div>
            </div>
            <div class="card-bot">
              <div class="item">
                <span class="k">Trống:</span>
                <span class="v green-text">{hw.disks[0]?.free_gb || 0} GB</span>
              </div>
              <div class="item">
                <span class="k">Tổng ổ đĩa:</span>
                <span class="v">{hw.disks[0]?.total_gb || 0} GB ({hw.disks[0]?.file_system || 'NTFS'})</span>
              </div>
            </div>
          </div>

          <!-- Card Mạng Card -->
          <div class="gauge-card">
            <div class="card-top">
              <span class="name">Kết nối mạng</span>
            </div>
            <div class="net-status-wrap">
              <div class="net-badge">
                <span class="pulse-dot"></span>
                <span>{hw.network.interface_type}</span>
              </div>
              <div class="net-speed-val">~{hw.network.estimated_speed_mbps} <span class="unit">Mbps</span></div>
              <div class="net-dir">
                <span>Tải về: {hw.network.rx_mb_per_sec} MB/giây</span>
                <span>Tải lên: {hw.network.tx_mb_per_sec} MB/giây</span>
              </div>
            </div>
            <div class="card-bot">
              <div class="item">
                <span class="k">Giao diện:</span>
                <span class="v" title={hw.network.primary_interface_name}>{hw.network.primary_interface_name}</span>
              </div>
            </div>
          </div>
        </div>

        <!-- Trạng thái tổng quan & Đánh giá tài nguyên thực tế -->
        <div class="system-summary-card">
          <div class="summary-left">
            <div class="health-badge" class:good={hw.ram.used_percent < 80} class:warn={hw.ram.used_percent >= 80}>
              <span>{hw.ram.used_percent >= 85 ? 'RAM ở mức sử dụng cao' : 'Trạng thái hệ thống ổn định'}</span>
            </div>
            <h2>Đánh giá khả năng xử lý video</h2>
            <p>
              {hw.ram.used_percent >= 85
                ? `RAM đang sử dụng ở mức cao (${hw.ram.used_percent}%, còn ${hw.ram.free_gb} GB khả dụng). CPU đang ở mức ${hw.cpu.global_usage_percent}%. Hệ thống có thể xử lý video nhưng cần theo dõi mức tiêu thụ bộ nhớ.`
                : `Tài nguyên CPU (${hw.cpu.global_usage_percent}%) và RAM (${hw.ram.free_gb} GB khả dụng) đang trong ngưỡng ổn định. Ổ đĩa còn ${hw.disks[0]?.free_gb || 0} GB trống, đáp ứng tốt cho tác vụ phân tích video.`}
            </p>
          </div>
          <div class="summary-specs">
            <div class="spec-row">
              <span class="sk">Hệ điều hành:</span>
              <span class="sv">{hw.os.os_name} ({hw.os.architecture})</span>
            </div>
            <div class="spec-row">
              <span class="sk">Thời gian mở máy:</span>
              <span class="sv">{hw.os.uptime_formatted}</span>
            </div>
            <div class="spec-row">
              <span class="sk">Tên máy tính:</span>
              <span class="sv">{hw.os.hostname}</span>
            </div>
          </div>
        </div>
      </div>

    <!-- ========================================================================= -->
    <!-- CHẾ ĐỘ 2: DÀNH CHO DÂN KỸ THUẬT & MÔN HỆ ĐIỀU HÀNH (ENGINEER MODE) -->
    <!-- ========================================================================= -->
    {:else}
      <div class="engineer-view animate-fade">
        <!-- Kernel & Scheduler Banner -->
        <div class="telemetry-bar">
          <div class="tele-item">
            <span class="k">PID MÁY CHỦ</span>
            <span class="v cyan">{osData.server_pid}</span>
          </div>
          <div class="tele-item">
            <span class="k">GIAI ĐOẠN XỬ LÝ</span>
            <span class="v yellow">{formatPhaseName(osData.current_phase.name)}</span>
          </div>
          <div class="tele-item">
            <span class="k">SEMAPHORE KHẢ DỤNG</span>
            <span class="v green-text">{osData.synchronization.available_pipeline_permits} / {osData.synchronization.max_pipeline_permits}</span>
          </div>
          <div class="tele-item">
            <span class="k">TIẾN TRÌNH ZOMBIE</span>
            <span class="v green-text">0 (Đã thu hồi toàn bộ)</span>
          </div>
          <div class="tele-item">
            <span class="k">SỐ LƯỢT CẤP PHÁT KHÓA</span>
            <span class="v">{osData.synchronization.mutex_acquisitions} lượt</span>
          </div>
        </div>

        <!-- Tiến trình chuyển dịch 3 Giai đoạn HĐH (luôn lưu vết GĐ 1 & GĐ 2.1 dù kết thúc trong vài chục ms) -->
        <div class="tech-card phase-stepper-card">
          <div class="card-head">
            <h3>Lộ trình 3 giai đoạn xử lý HĐH (Lưu vết đầy đủ)</h3>
          </div>
          <div class="phase-stepper">
            {#each PIPELINE_STAGES as st}
              {@const ev = getLatestStageEvent(st.sub)}
              {@const stStatus = ev ? ev.status : 'pending'}
              <div
                class="phase-pill"
                class:active={stStatus === 'active'}
                class:completed={stStatus === 'completed'}
                class:skipped={stStatus === 'skipped'}
                class:failed={stStatus === 'failed' || stStatus === 'aborted'}
              >
                <div class="pill-top">
                  <span class="pill-code">{st.short}</span>
                  <span class="pill-state">
                    {#if stStatus === 'active'}
                      Đang chạy
                    {:else if stStatus === 'completed'}
                      Hoàn tất
                    {:else if stStatus === 'skipped'}
                      Bỏ qua (.mp4)
                    {:else if stStatus === 'failed' || stStatus === 'aborted'}
                      Lỗi / Hủy
                    {:else}
                      Chưa chạy
                    {/if}
                  </span>
                </div>
                <div class="pill-title">{st.title}</div>
                <div class="pill-meta">
                  <div class="pill-metric">
                    <span class="pill-k">Thời gian</span>
                    <span class="pill-v">{ev ? formatDuration(ev.duration_ms) : '—'}</span>
                  </div>
                  <div class="pill-metric">
                    <span class="pill-k">CPU</span>
                    <span class="pill-v" class:pill-cpu={ev?.peak_cpu_percent != null} class:pill-empty={ev?.peak_cpu_percent == null}>
                      {ev?.peak_cpu_percent != null ? `${ev.peak_cpu_percent}%` : '—'}
                    </span>
                  </div>
                </div>
              </div>
            {/each}
          </div>
        </div>

        <!-- Biểu đồ Sóng Thời Gian Thực -->
        <div class="tech-card wave-card">
          <div class="card-head wave-head">
            <div>
              <h3>Biểu đồ tải CPU &amp; RAM theo giai đoạn tiến trình</h3>
              <span class="wave-sub">
                Tách riêng <strong>CPU ứng dụng + ffprobe/ffmpeg</strong> (đo trực tiếp qua <code>GetProcessTimes</code>) khỏi nhiễu nền hệ điều hành
              </span>
            </div>
            <div class="chart-controls">
              <span class="tag">60 giây gần nhất (0.5s/mẫu)</span>
            </div>
          </div>
          <div class="canvas-container">
            <canvas bind:this={streamCanvas}></canvas>
          </div>
        </div>

        <!-- Hàng 2: Bảng PCB Thời Gian Thực & Bộ Lập Lịch Scheduler -->
        <div class="tech-row-split">
          <!-- Bảng PCB -->
          <div class="tech-card pcb-card">
            <div class="card-head">
              <h3>Danh sách tiến trình con (PCB)</h3>
              <span class="tag">Đã thu hồi: {osData.process_table.reaped_processes_count}</span>
            </div>
            <div class="table-wrap">
              <table class="tech-table">
                <thead>
                  <tr>
                    <th>STT</th>
                    <th>PID</th>
                    <th>Chương trình</th>
                    <th>Trạng thái</th>
                    <th>Exit Code</th>
                    <th>CPU (%)</th>
                    <th>Thời gian chạy</th>
                  </tr>
                </thead>
                <tbody>
                  {#if osData.process_table.active_child_processes.length === 0 && osData.process_table.recent_pcb_history.length === 0}
                    <tr>
                      <td colspan="7" class="center-text">Chưa có tiến trình con nào được kích hoạt.</td>
                    </tr>
                  {:else}
                    <!-- Active processes -->
                    {#each osData.process_table.active_child_processes as p}
                      <tr class="running-row">
                        <td>#{p.record_id}</td>
                        <td><span class="pid-badge running">{p.os_pid}</span></td>
                        <td><code>{p.program}</code></td>
                        <td><span class="status-badge running">ĐANG CHẠY</span></td>
                        <td>—</td>
                        <td>{p.cpu_usage_percent != null ? `${p.cpu_usage_percent}%` : '...'}</td>
                        <td>{p.duration_ms ? `${p.duration_ms} ms` : 'Đang chạy'}</td>
                      </tr>
                    {/each}
                    <!-- History reaped processes -->
                    {#each osData.process_table.recent_pcb_history.slice(0, 8) as p}
                      <tr>
                        <td>#{p.record_id}</td>
                        <td><span class="pid-badge">{p.os_pid}</span></td>
                        <td><code>{p.program}</code></td>
                        <td><span class="status-badge reaped">ĐÃ THU HỒI</span></td>
                        <td><code>exit({p.exit_code ?? 0})</code></td>
                        <td>
                          {#if p.cpu_usage_percent != null}
                            <span class="cpu-pill">{p.cpu_usage_percent}%</span>
                          {:else}
                            —
                          {/if}
                        </td>
                        <td>{p.duration_ms != null ? `${p.duration_ms} ms` : '—'}</td>
                      </tr>
                    {/each}
                  {/if}
                </tbody>
              </table>
            </div>
          </div>

          <!-- Bộ Điều Phối HĐH & Lock Hierarchy -->
          <div class="tech-card sched-card">
            <div class="card-head">
              <h3>Cơ chế đồng bộ và điều phối tiến trình</h3>
            </div>
            <div class="sched-content">
              <div class="sched-metric">
                <span class="sk">Thứ tự sử dụng các cơ chế đồng bộ:</span>
                <span class="sv code-font">
                  {#each formatLockPolicyList(osData.synchronization.lock_ordering_policy) as item}
                    <div>{item}</div>
                  {/each}
                </span>
              </div>
              <div class="sched-metric">
                <span class="sk">Hàng đợi tác vụ:</span>
                <span class="sv">{osData.scheduler.queued_jobs} tác vụ đang chờ | {osData.scheduler.running_jobs} tác vụ đang chạy</span>
              </div>
              <div class="sched-metric">
                <span class="sk">Thời gian chờ trung bình:</span>
                <span class="sv highlight">{osData.scheduler.avg_waiting_time_ms.toFixed(1)} ms</span>
              </div>
              <div class="sched-metric">
                <span class="sk">Thời gian xử lý trung bình:</span>
                <span class="sv highlight">{osData.scheduler.avg_turnaround_time_ms.toFixed(1)} ms</span>
              </div>

              <!-- System Call Inspector -->
              <div class="syscall-box">
                <h4>Các API và hàm hệ thống đang sử dụng:</h4>
                <div class="syscall-list">
                  <div class="sc-item">
                    <span class="sc-op">Khởi tạo tiến trình:</span>
                    <span class="sc-fn">CreateProcessW() / fork() + execve()</span>
                  </div>
                  <div class="sc-item">
                    <span class="sc-op">Chờ và thu hồi tiến trình con:</span>
                    <span class="sc-fn">wait_with_output() / waitpid()</span>
                  </div>
                  <div class="sc-item">
                    <span class="sc-op">Đo CPU cây tiến trình cha/con:</span>
                    <span class="sc-fn">OpenProcess() & GetProcessTimes()</span>
                  </div>
                  <div class="sc-item">
                    <span class="sc-op">Thu thập thông tin CPU và RAM:</span>
                    <span class="sc-fn">GetSystemTimes() & GlobalMemoryStatusEx()</span>
                  </div>
                  <div class="sc-item">
                    <span class="sc-op">Kiểm tra dung lượng ổ đĩa:</span>
                    <span class="sc-fn">GetDiskFreeSpaceExW()</span>
                  </div>
                </div>
              </div>
            </div>
          </div>
        </div>
      </div>
    {/if}
  {/if}
</div>

<style>
  .monitor-page {
    max-width: 1280px;
    margin: 0 auto;
    padding: 24px;
    color: #f1f5f9;
  }

  .page-header {
    display: flex;
    justify-content: space-between;
    align-items: center;
    flex-wrap: wrap;
    gap: 16px;
    margin-bottom: 24px;
    padding-bottom: 16px;
    border-bottom: 1px solid var(--subtle-border);
  }

  .titles h1 {
    font-size: 24px;
    font-weight: 700;
    margin: 0 0 4px 0;
    color: var(--text-strong);
  }

  .subtitle {
    font-size: 14px;
    color: var(--text-muted);
    margin: 0;
  }

  /* Mode Switcher Button Group */
  .mode-switcher {
    display: flex;
    background: var(--panel-bg);
    padding: 4px;
    border-radius: 10px;
    border: 1px solid var(--border);
  }

  .switch-btn {
    background: transparent;
    border: none;
    padding: 8px 16px;
    border-radius: 8px;
    color: var(--text-muted);
    font-size: 13px;
    font-weight: 600;
    cursor: pointer;
    transition: all 0.2s ease;
  }

  .switch-btn.active {
    background: #3b82f6;
    color: #ffffff;
    box-shadow: 0 2px 8px rgba(59, 130, 246, 0.4);
  }

  /* ================= User Mode Styling ================= */
  .gauges-grid {
    display: grid;
    grid-template-columns: repeat(auto-fit, minmax(260px, 1fr));
    gap: 20px;
    margin-bottom: 24px;
  }

  .gauge-card {
    background: var(--panel-card);
    border: 1px solid var(--subtle-border);
    border-radius: 14px;
    padding: 20px;
    display: flex;
    flex-direction: column;
    justify-content: space-between;
    box-shadow: var(--shadow-card);
    transition: transform 0.2s ease, border-color 0.2s ease;
  }

  .gauge-card:hover {
    transform: translateY(-2px);
    border-color: rgba(59, 130, 246, 0.4);
  }

  .card-top {
    display: flex;
    align-items: center;
    gap: 8px;
    margin-bottom: 16px;
  }

  .card-top .name {
    font-size: 15px;
    font-weight: 600;
    color: var(--text-body);
  }

  /* Radial Circle Gauge using CSS Conic Gradient */
  .radial-wrap {
    display: flex;
    justify-content: center;
    align-items: center;
    margin: 10px 0 20px 0;
  }

  .radial-ring {
    width: 140px;
    height: 140px;
    border-radius: 50%;
    background: conic-gradient(var(--color) var(--pct), var(--track-bg) 0deg);
    display: flex;
    justify-content: center;
    align-items: center;
    box-shadow: 0 4px 14px rgba(0, 0, 0, 0.16);
  }

  .inner-circle {
    width: 110px;
    height: 110px;
    border-radius: 50%;
    background: var(--panel-card);
    display: flex;
    flex-direction: column;
    justify-content: center;
    align-items: center;
  }

  .inner-circle .val {
    font-size: 24px;
    font-weight: 800;
    color: var(--text-strong);
  }

  .inner-circle .lbl {
    font-size: 11px;
    color: var(--text-muted);
  }

  .card-bot {
    font-size: 13px;
    display: flex;
    flex-direction: column;
    gap: 6px;
    border-top: 1px solid var(--subtle-border-2);
    padding-top: 12px;
  }

  .card-bot .item {
    display: flex;
    justify-content: space-between;
    gap: 8px;
  }

  .card-bot .k {
    color: var(--text-muted);
  }

  .card-bot .v {
    color: var(--text-title);
    font-weight: 500;
    text-align: right;
  }

  /* Network Card Specific */
  .net-status-wrap {
    display: flex;
    flex-direction: column;
    align-items: center;
    justify-content: center;
    margin: 20px 0;
  }

  .net-badge {
    display: flex;
    align-items: center;
    gap: 6px;
    background: rgba(34, 197, 94, 0.15);
    color: var(--ok-text);
    padding: 4px 10px;
    border-radius: 20px;
    font-size: 12px;
    font-weight: 600;
  }

  .pulse-dot {
    width: 8px;
    height: 8px;
    border-radius: 50%;
    background: #22c55e;
    box-shadow: 0 0 8px #22c55e;
  }

  .net-speed-val {
    font-size: 32px;
    font-weight: 800;
    margin: 10px 0;
    color: var(--text-strong);
  }

  .net-speed-val .unit {
    font-size: 14px;
    font-weight: 500;
    color: var(--text-muted);
  }

  .net-dir {
    display: flex;
    flex-direction: column;
    gap: 4px;
    font-size: 12px;
    color: var(--text-soft);
    text-align: center;
  }

  /* System Summary Banner */
  .system-summary-card {
    background: var(--panel-bg);
    border: 1px solid rgba(59, 130, 246, 0.28);
    border-radius: 14px;
    padding: 24px;
    display: flex;
    justify-content: space-between;
    align-items: center;
    flex-wrap: wrap;
    gap: 24px;
    box-shadow: var(--shadow-card);
  }

  .summary-left {
    max-width: 600px;
  }

  .health-badge {
    display: inline-flex;
    align-items: center;
    background: rgba(34, 197, 94, 0.15);
    color: var(--ok-text);
    padding: 6px 12px;
    border-radius: 8px;
    font-size: 13px;
    font-weight: 600;
    margin-bottom: 12px;
  }

  .summary-left h2 {
    font-size: 20px;
    margin: 0 0 8px 0;
    color: var(--text-strong);
  }

  .summary-left p {
    font-size: 14px;
    color: var(--text-muted);
    line-height: 1.6;
    margin: 0;
  }

  .summary-specs {
    display: flex;
    flex-direction: column;
    gap: 10px;
    background: var(--panel-card);
    border: 1px solid var(--subtle-border);
    padding: 16px 20px;
    border-radius: 10px;
    min-width: 280px;
  }

  .spec-row {
    display: flex;
    justify-content: space-between;
    font-size: 13px;
  }

  .spec-row .sk {
    color: var(--text-muted);
  }

  .spec-row .sv {
    color: var(--text-title);
    font-weight: 600;
  }

  /* ================= Engineer Mode Styling ================= */
  .telemetry-bar {
    display: grid;
    grid-template-columns: 0.75fr 1.65fr 0.9fr 1.15fr 0.95fr;
    gap: 12px;
    margin-bottom: 20px;
  }

  @media (max-width: 1120px) {
    .telemetry-bar {
      grid-template-columns: repeat(auto-fit, minmax(190px, 1fr));
    }
  }

  .tele-item {
    background: var(--panel-bg);
    border: 1px solid var(--subtle-border);
    border-radius: 10px;
    padding: 12px 16px;
    display: flex;
    flex-direction: column;
    justify-content: space-between;
    gap: 6px;
    min-width: 0;
    box-shadow: var(--shadow-card);
  }

  .tele-item .k {
    font-size: 11px;
    font-weight: 600;
    color: var(--text-muted);
    text-transform: uppercase;
    letter-spacing: 0.5px;
    white-space: nowrap;
  }

  .tele-item .v {
    font-size: 14px;
    font-weight: 700;
    line-height: 1.35;
    color: var(--text-strong);
  }

  .tech-card {
    background: var(--panel-bg);
    border: 1px solid var(--subtle-border);
    border-radius: 12px;
    padding: 20px 22px;
    margin-bottom: 20px;
    box-shadow: var(--shadow-card);
  }

  .card-head {
    display: flex;
    justify-content: space-between;
    align-items: center;
    gap: 12px;
    flex-wrap: wrap;
    margin-bottom: 16px;
  }

  .card-head h3 {
    font-size: 16px;
    font-weight: 600;
    margin: 0;
    color: var(--text-body);
  }

  .tag {
    background: rgba(59, 130, 246, 0.14);
    color: var(--accent-blue);
    padding: 5px 10px;
    border-radius: 6px;
    font-size: 11px;
    font-weight: 600;
    white-space: nowrap;
    flex-shrink: 0;
  }

  .canvas-container {
    height: 270px;
    width: 100%;
  }

  /* 3-Phase Execution Stepper */
  .phase-stepper {
    display: grid;
    grid-template-columns: repeat(6, minmax(0, 1fr));
    gap: 12px;
  }

  @media (max-width: 1180px) {
    .phase-stepper {
      grid-template-columns: repeat(3, minmax(0, 1fr));
    }
  }

  @media (max-width: 640px) {
    .phase-stepper {
      grid-template-columns: repeat(2, minmax(0, 1fr));
    }
  }

  .phase-pill {
    background: var(--panel-deep);
    border: 1px solid var(--border);
    border-radius: 10px;
    padding: 12px 13px;
    display: flex;
    flex-direction: column;
    gap: 8px;
    min-width: 0;
    transition: border-color 0.2s ease, background 0.2s ease;
  }

  .phase-pill.active {
    background: rgba(249, 115, 22, 0.12);
    border-color: rgba(249, 115, 22, 0.6);
    box-shadow: 0 0 12px rgba(249, 115, 22, 0.15);
  }

  .phase-pill.completed {
    background: rgba(34, 197, 94, 0.1);
    border-color: rgba(34, 197, 94, 0.35);
  }

  .phase-pill.skipped {
    background: rgba(148, 163, 184, 0.08);
    border-style: dashed;
    border-color: rgba(148, 163, 184, 0.38);
  }

  .phase-pill.failed {
    background: rgba(239, 68, 68, 0.1);
    border-color: rgba(239, 68, 68, 0.45);
  }

  .pill-top {
    display: flex;
    justify-content: space-between;
    align-items: center;
    gap: 6px;
  }

  .pill-code {
    font-family: monospace;
    font-size: 11px;
    font-weight: 700;
    color: var(--accent-blue);
    white-space: nowrap;
  }

  .phase-pill.active .pill-code {
    color: #ea580c;
  }

  .phase-pill.completed .pill-code {
    color: var(--ok-text);
  }

  .pill-state {
    font-size: 10px;
    font-weight: 600;
    color: var(--text-muted);
    white-space: nowrap;
    flex-shrink: 0;
  }

  .phase-pill.active .pill-state {
    color: #ea580c;
  }

  .phase-pill.completed .pill-state {
    color: var(--ok-text);
  }

  .pill-title {
    font-size: 12.5px;
    font-weight: 600;
    color: var(--text-body);
    line-height: 1.35;
    min-height: 34px;
  }

  .pill-meta {
    display: flex;
    flex-direction: column;
    gap: 5px;
    margin-top: auto;
    padding-top: 8px;
    border-top: 1px solid var(--subtle-border);
    font-size: 11.5px;
    color: var(--text-muted);
  }

  .pill-metric {
    display: flex;
    justify-content: space-between;
    align-items: center;
    gap: 8px;
    white-space: nowrap;
  }

  .pill-k {
    color: var(--text-muted);
  }

  .pill-v {
    color: var(--text-body);
    font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
    font-weight: 600;
    font-variant-numeric: tabular-nums;
    white-space: nowrap;
  }

  .pill-cpu {
    color: #ea580c;
    font-weight: 600;
  }

  .pill-empty {
    color: var(--text-muted);
    font-weight: 400;
  }

  .wave-sub code {
    background: var(--surface-2);
    color: var(--accent-blue);
    padding: 1px 5px;
    border-radius: 4px;
    font-size: 11px;
  }

  .wave-head {
    align-items: flex-start;
  }

  .wave-sub {
    display: block;
    font-size: 12px;
    color: var(--text-muted);
    margin-top: 4px;
  }

  .wave-sub strong {
    color: #ea580c;
  }

  .chart-controls {
    display: flex;
    align-items: center;
    gap: 8px;
    flex-wrap: wrap;
  }

  .cpu-pill {
    display: inline-block;
    background: rgba(249, 115, 22, 0.16);
    color: #ea580c;
    padding: 2px 6px;
    border-radius: 4px;
    font-family: monospace;
    font-size: 12px;
    font-weight: 600;
  }

  .tech-row-split {
    display: grid;
    grid-template-columns: minmax(0, 1.6fr) minmax(0, 1fr);
    gap: 20px;
    align-items: start;
  }

  @media (max-width: 1100px) {
    .tech-row-split {
      grid-template-columns: 1fr;
    }
  }

  /* PCB Table */
  .table-wrap {
    overflow-x: auto;
  }

  .tech-table {
    width: 100%;
    border-collapse: collapse;
    font-size: 13px;
  }

  .tech-table th {
    text-align: left;
    padding: 10px 10px;
    color: var(--text-muted);
    border-bottom: 1px solid var(--subtle-border);
    font-size: 12px;
    text-transform: uppercase;
    white-space: nowrap;
  }

  .tech-table td {
    padding: 10px 10px;
    border-bottom: 1px solid var(--subtle-border-2);
    white-space: nowrap;
    color: var(--text-body);
  }

  .pid-badge {
    background: var(--panel-card);
    color: var(--text-muted);
    padding: 2px 6px;
    border-radius: 4px;
    font-family: monospace;
    font-size: 12px;
    white-space: nowrap;
    border: 1px solid var(--subtle-border);
  }

  .pid-badge.running {
    background: rgba(34, 197, 94, 0.2);
    color: var(--ok-text);
  }

  .status-badge {
    display: inline-block;
    padding: 3px 8px;
    border-radius: 4px;
    font-size: 11px;
    font-weight: 700;
    white-space: nowrap;
    text-align: center;
  }

  .status-badge.reaped {
    background: rgba(148, 163, 184, 0.18);
    color: var(--text-soft);
  }

  .status-badge.running {
    background: rgba(34, 197, 94, 0.2);
    color: var(--ok-text);
  }

  /* Scheduler card */
  .sched-content {
    display: flex;
    flex-direction: column;
    gap: 12px;
  }

  .sched-metric {
    display: flex;
    justify-content: space-between;
    gap: 12px;
    font-size: 13px;
    border-bottom: 1px solid var(--subtle-border-2);
    padding-bottom: 8px;
  }

  .sched-metric .sk {
    color: var(--text-muted);
    flex-shrink: 0;
  }

  .sched-metric .sv {
    text-align: right;
    color: var(--text-body);
  }

  .code-font {
    font-family: monospace;
    color: var(--accent-blue);
    font-size: 12px;
    text-align: right;
  }

  /* System Call Inspector */
  .syscall-box {
    margin-top: 8px;
    background: var(--panel-card);
    padding: 14px;
    border-radius: 8px;
    border: 1px solid var(--subtle-border);
  }

  .syscall-box h4 {
    margin: 0 0 10px 0;
    font-size: 13px;
    color: var(--text-body);
  }

  .syscall-list {
    display: flex;
    flex-direction: column;
    gap: 6px;
  }

  .sc-item {
    display: flex;
    justify-content: space-between;
    align-items: baseline;
    gap: 12px;
    font-size: 12px;
  }

  .sc-op {
    color: var(--text-muted);
  }

  .sc-fn {
    font-family: monospace;
    color: var(--warn-text);
    text-align: right;
  }

  /* Helper text colors */
  .green-text {
    color: var(--ok-text) !important;
  }
  .yellow {
    color: var(--warn-text) !important;
  }
  .cyan {
    color: var(--accent-blue) !important;
  }
  .highlight {
    color: #2563eb !important;
  }

  .animate-fade {
    animation: fadeIn 0.3s ease-in-out;
  }

  @keyframes fadeIn {
    from {
      opacity: 0;
      transform: translateY(6px);
    }
    to {
      opacity: 1;
      transform: translateY(0);
    }
  }

  .loading-box,
  .error-box {
    padding: 30px;
    text-align: center;
    border-radius: 12px;
    background: var(--panel-card);
    margin: 20px 0;
  }

  .error-box {
    color: var(--danger-text);
    border: 1px solid rgba(239, 68, 68, 0.3);
  }
</style>
