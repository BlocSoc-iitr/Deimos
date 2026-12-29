// Empty means same-origin: the rewrite in next.config.ts proxies /api to the backend.
export const API_URL = process.env.NEXT_PUBLIC_API_URL || '';

export interface Filters {
  circuits: string[];
  frameworks: string[];
  languages: string[];
  platforms: string[];
  benchmarkVersion?: number;
}

export async function fetchFilters(): Promise<Filters> {
  const response = await fetch(`${API_URL}/api/filters`);
  if (!response.ok) throw new Error('Failed to fetch filters');
  const data = await response.json();
  const values = (key: Exclude<keyof Filters, 'benchmarkVersion'>): string[] =>
    (data[key] ?? []).filter((value: string) => value !== 'all');
  return {
    circuits: values('circuits'),
    frameworks: values('frameworks'),
    languages: values('languages'),
    platforms: values('platforms'),
    benchmarkVersion: data.benchmarkVersion,
  };
}
