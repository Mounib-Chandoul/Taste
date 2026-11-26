import { HttpErrorResponse, HttpClient } from '@angular/common/http';
import { Component, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';

type GateState = 'idle' | 'checking' | 'ready' | 'error';

interface PortalDownload {
  id: string;
  label: string;
  filename: string;
  size: number;
  available: boolean;
}

interface RedeemResponse {
  token?: string;
  expires_in?: number;
  filename?: string;
}

interface PortalInfo {
  filename?: string;
  size?: number;
  available?: boolean;
  downloads?: PortalDownload[];
  github_url?: string;
}

interface DetailBody {
  detail?: unknown;
}

@Component({
  selector: 'app-root',
  imports: [FormsModule],
  templateUrl: './app.html',
})
export class App {
  private readonly http = inject(HttpClient);

  readonly code = signal('');
  readonly state = signal<GateState>('idle');
  readonly message = signal('');
  readonly downloads = signal<PortalDownload[]>([]);
  readonly githubUrl = signal('https://github.com/Mounib-Chandoul/Taste');
  readonly year = new Date().getFullYear();

  // Kept in memory only: reloading the page intentionally needs the code again.
  private grant = '';

  constructor() {
    this.http.get<PortalInfo>('/portal/info').subscribe({
      next: (info) => {
        if (!info) return;
        if (info.github_url) this.githubUrl.set(info.github_url);
        if (info.downloads?.length) {
          this.downloads.set(info.downloads.filter((item) => item.available));
          return;
        }
        // Older server without the download list: keep the hosted APK working.
        if (info.filename) {
          this.downloads.set([
            {
              id: 'hosted-apk',
              label: 'Music Lab',
              filename: info.filename,
              size: info.size ?? 0,
              available: info.available !== false,
            },
          ]);
        }
      },
      error: () => {
        // The gate still works if the info probe fails.
      },
    });
  }

  file(id: string): PortalDownload | undefined {
    return this.downloads().find((item) => item.id === id);
  }

  size(id: string): string {
    const bytes = this.file(id)?.size ?? 0;
    return bytes ? `${(bytes / 1048576).toFixed(1)} MB` : '';
  }

  onCodeInput(value: string): void {
    this.code.set(value);
    if (this.state() === 'error') {
      this.state.set('idle');
      this.message.set('');
    }
  }

  redeem(): void {
    const raw = this.code().trim();
    if (!raw) {
      this.state.set('error');
      this.message.set('Enter the invite code your admin gave you.');
      return;
    }
    this.state.set('checking');
    this.message.set('');

    this.http.post<RedeemResponse>('/portal/redeem', { code: raw }).subscribe({
      next: (body) => {
        if (!body || typeof body.token !== 'string' || !body.token) {
          this.state.set('error');
          this.message.set('The server returned an unexpected response.');
          return;
        }
        this.grant = body.token;
        this.state.set('ready');
        this.message.set('Code accepted. Your downloads are unlocked below.');
      },
      error: (error: HttpErrorResponse) => {
        this.state.set('error');
        const detail = (error.error as DetailBody | null)?.detail;
        this.message.set(
          typeof detail === 'string'
            ? detail
            : 'Could not reach the server. Try again.',
        );
      },
    });
  }

  download(id: string): void {
    if (!this.grant) {
      this.state.set('error');
      this.message.set('That download link expired. Enter your code again.');
      return;
    }
    const filename = this.file(id)?.filename ?? 'MusicLab.apk';
    this.http
      .get(`/portal/download?file=${encodeURIComponent(id)}`, {
        headers: { Authorization: `Bearer ${this.grant}` },
        responseType: 'blob',
      })
      .subscribe({
        next: (blob: Blob) => {
          const url = URL.createObjectURL(blob);
          const link = document.createElement('a');
          link.href = url;
          link.download = filename;
          document.body.appendChild(link);
          link.click();
          link.remove();
          setTimeout(() => URL.revokeObjectURL(url), 1000);
        },
        error: (error: HttpErrorResponse) => {
          if (error.status === 401) {
            this.state.set('error');
            this.grant = '';
            this.message.set('Download link expired. Enter your code again.');
          } else {
            this.message.set('Download failed. Please try again.');
          }
        },
      });
  }

  reset(): void {
    this.grant = '';
    this.code.set('');
    this.state.set('idle');
    this.message.set('');
  }
}
