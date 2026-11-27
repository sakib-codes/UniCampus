import { createBrowserClient } from "@supabase/ssr";
import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { supabaseCircuitBreaker, withExponentialBackoff } from "@/lib/scalability/resilience";

const supabaseUrl = process.env.NEXT_PUBLIC_SUPABASE_URL || "";
const supabaseAnonKey = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY || "";

let supabaseInstance: SupabaseClient | null = null;
let serverAdminInstance: SupabaseClient | null = null;

/** Returns true when live Supabase credentials are configured in environment variables */
export function isSupabaseConfigured(): boolean {
  return Boolean(supabaseUrl && supabaseAnonKey);
}

/** Browser / Public Anon Supabase Client (cookie-backed via @supabase/ssr, singleton cached) */
export function getSupabaseClient(): SupabaseClient | null {
  if (supabaseInstance) return supabaseInstance;

  if (isSupabaseConfigured()) {
    try {
      supabaseInstance = createBrowserClient(supabaseUrl, supabaseAnonKey, {
        db: {
          schema: "public" as const,
        },
        global: {
          headers: {
            "x-client-info": "unicampus-web/2.0",
          },
        },
      });
      return supabaseInstance;
    } catch (e) {
      console.warn("Could not initialize Supabase client:", e);
      return null;
    }
  }

  return null;
}

/**
 * Isolated non-persisting Supabase client used when an Admin provisions/invites
 * a new user account so `auth.signUp` never overwrites the Admin's own session.
 */
export function createEphemeralAuthClient(): SupabaseClient | null {
  if (!supabaseUrl || !supabaseAnonKey) return null;
  try {
    return createClient(supabaseUrl, supabaseAnonKey, {
      auth: {
        persistSession: false,
        autoRefreshToken: false,
        detectSessionInUrl: false,
        storageKey: "unicampus-ephemeral-invite-auth",
      },
      db: { schema: "public" },
    });
  } catch {
    return null;
  }
}

/**
 * Server-side Supabase Client for Next.js API Routes / Server Actions.
 * Uses SUPABASE_SERVICE_ROLE_KEY when present (for trusted server mutations & atomic RPCs).
 */
export function getSupabaseServerClient(): SupabaseClient | null {
  if (typeof window !== "undefined") return getSupabaseClient();
  if (serverAdminInstance) return serverAdminInstance;

  const serviceRoleKey = process.env.SUPABASE_SERVICE_ROLE_KEY || supabaseAnonKey;
  if (!supabaseUrl || !serviceRoleKey) return null;

  serverAdminInstance = createClient(supabaseUrl, serviceRoleKey, {
    auth: {
      persistSession: false,
      autoRefreshToken: false,
    },
  });
  return serverAdminInstance;
}

export type StorageBucketName =
  | "avatars"
  | "academic-documents"
  | "assignment-submissions"
  | "notices"
  | "course-materials";

const PRIVATE_STORAGE_BUCKETS = new Set<StorageBucketName>([
  "academic-documents",
  "assignment-submissions",
]);

export function buildAuthenticatedStorageUrl(
  bucket: StorageBucketName,
  path: string
): string {
  const cleanPath = path.replace(/^\/+/, "");
  if (supabaseUrl) {
    return `${supabaseUrl.replace(/\/+$/, "")}/storage/v1/object/authenticated/${bucket}/${cleanPath}`;
  }
  return `storage://${bucket}/${cleanPath}`;
}

export function extractPrivateStorageRef(
  urlOrPath: string | null | undefined
): { bucket: "academic-documents" | "assignment-submissions"; path: string } | null {
  if (!urlOrPath || typeof urlOrPath !== "string") return null;
  const trimmed = urlOrPath.trim();
  if (!trimmed) return null;

  const storageProto = trimmed.match(
    /^storage:\/\/(academic-documents|assignment-submissions)\/(.+)$/
  );
  if (storageProto) {
    return {
      bucket: storageProto[1] as "academic-documents" | "assignment-submissions",
      path: decodeURIComponent(storageProto[2].split("?")[0]),
    };
  }

  const supabaseObjectMatch = trimmed.match(
    /\/storage\/v1\/object\/(?:authenticated|sign|public)\/(academic-documents|assignment-submissions)\/([^?]+)/
  );
  if (supabaseObjectMatch) {
    return {
      bucket: supabaseObjectMatch[1] as "academic-documents" | "assignment-submissions",
      path: decodeURIComponent(supabaseObjectMatch[2]),
    };
  }

  return null;
}

export async function resolveStorageAccessUrl(
  urlOrPath: string | null | undefined,
  expiresInSeconds: number = 3600
): Promise<string | null> {
  if (!urlOrPath || typeof urlOrPath !== "string") return null;
  const trimmed = urlOrPath.trim();
  if (!trimmed) return null;

  const ref = extractPrivateStorageRef(trimmed);
  if (!ref) {
    return trimmed;
  }

  const client = getSupabaseClient();
  if (!client) {
    return trimmed;
  }

  try {
    const { data, error } = await client.storage
      .from(ref.bucket)
      .createSignedUrl(ref.path, expiresInSeconds);
    if (error || !data?.signedUrl) {
      return null;
    }
    return data.signedUrl;
  } catch {
    return null;
  }
}

/**
 * Direct Browser-to-Supabase Storage Upload
 * Uploads photos, SSC/HSC marksheets, course materials, notices, or assignment files
 * directly to object storage, keeping heavy binary streams off the Next.js server.
 */
export async function uploadFileDirectToStorage(
  bucket: StorageBucketName,
  filePath: string,
  file: File,
  options?: { contentType?: string; signedUrlSeconds?: number }
): Promise<{ publicUrl: string | null; path: string; fallback: boolean }> {
  const client = getSupabaseClient();
  if (!client) {
    return { publicUrl: null, path: filePath, fallback: true };
  }

  return supabaseCircuitBreaker.execute<{
    publicUrl: string | null;
    path: string;
    fallback: boolean;
  }>(
    async () => {
      const uploaded = await withExponentialBackoff(async () => {
        const { data, error } = await client.storage
          .from(bucket)
          .upload(filePath, file, {
            upsert: true,
            cacheControl: "3600",
            ...(options?.contentType ? { contentType: options.contentType } : {}),
          });
        if (error) throw error;
        return data;
      });

      if (PRIVATE_STORAGE_BUCKETS.has(bucket)) {
        const { data: signedData, error: signedError } = await client.storage
          .from(bucket)
          .createSignedUrl(uploaded.path, options?.signedUrlSeconds ?? 3600);
        if (signedError || !signedData?.signedUrl) {
          throw new Error(
            signedError?.message || `Failed to create signed URL for ${bucket}.`
          );
        }
        return { publicUrl: signedData.signedUrl, path: uploaded.path, fallback: false };
      }

      const { data: urlData } = client.storage.from(bucket).getPublicUrl(uploaded.path);
      return { publicUrl: urlData.publicUrl, path: uploaded.path, fallback: false };
    }
  );
}
