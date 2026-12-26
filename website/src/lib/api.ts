// Empty = fetch same-origin (/api/...), which the Next rewrite proxies to the
// backend (see next.config.ts). Set NEXT_PUBLIC_API_URL only to hit a backend
// directly (e.g. local dev).
export const API_URL = process.env.NEXT_PUBLIC_API_URL || '';

export interface Filters {
  circuits: string[];
  frameworks: string[];
  languages: string[];
  platforms: string[];
}

export async function fetchFilters(): Promise<Filters> {
  const response = await fetch(`${API_URL}/api/filters`);
  if (!response.ok) throw new Error('Failed to fetch filters');
  const data = await response.json();
  const values = (key: keyof Filters): string[] =>
    (data[key] ?? []).filter((value: string) => value !== 'all');
  return {
    circuits: values('circuits'),
    frameworks: values('frameworks'),
    languages: values('languages'),
    platforms: values('platforms'),
  };
}
