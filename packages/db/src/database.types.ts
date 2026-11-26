export type Json =
  | string
  | number
  | boolean
  | null
  | { [key: string]: Json | undefined }
  | Json[]

export type Database = {
  // Allows to automatically instantiate createClient with right options
  // instead of createClient<Database, { PostgrestVersion: 'XX' }>(URL, KEY)
  __InternalSupabase: {
    PostgrestVersion: "17.1"
  }
  public: {
    Tables: {
      audit_log: {
        Row: {
          action: string
          actor: string | null
          actor_role: string | null
          at: string
          detail: Json
          id: number
          target_id: string | null
          target_kind: string | null
        }
        Insert: {
          action: string
          actor?: string | null
          actor_role?: string | null
          at?: string
          detail?: Json
          id?: never
          target_id?: string | null
          target_kind?: string | null
        }
        Update: {
          action?: string
          actor?: string | null
          actor_role?: string | null
          at?: string
          detail?: Json
          id?: never
          target_id?: string | null
          target_kind?: string | null
        }
        Relationships: []
      }
      blocks: {
        Row: {
          blocked_id: string
          blocker_id: string
          created_at: string
        }
        Insert: {
          blocked_id: string
          blocker_id: string
          created_at?: string
        }
        Update: {
          blocked_id?: string
          blocker_id?: string
          created_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "blocks_blocked_id_fkey"
            columns: ["blocked_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "blocks_blocker_id_fkey"
            columns: ["blocker_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      campus_mods: {
        Row: {
          campus_id: string
          created_at: string
          user_id: string
        }
        Insert: {
          campus_id: string
          created_at?: string
          user_id: string
        }
        Update: {
          campus_id?: string
          created_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "campus_mods_campus_id_fkey"
            columns: ["campus_id"]
            isOneToOne: false
            referencedRelation: "campuses"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "campus_mods_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: true
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      campuses: {
        Row: {
          city: string
          created_at: string
          email_domains: string[]
          id: string
          name: string
          seed: boolean
          short: string
          slug: string
          status: string
          tint: string
          verify_method: string
          wave: number
        }
        Insert: {
          city: string
          created_at?: string
          email_domains?: string[]
          id?: string
          name: string
          seed?: boolean
          short: string
          slug: string
          status?: string
          tint?: string
          verify_method: string
          wave?: number
        }
        Update: {
          city?: string
          created_at?: string
          email_domains?: string[]
          id?: string
          name?: string
          seed?: boolean
          short?: string
          slug?: string
          status?: string
          tint?: string
          verify_method?: string
          wave?: number
        }
        Relationships: []
      }
      club_members: {
        Row: {
          club_id: string
          joined_at: string
          role: string
          state: string
          user_id: string
        }
        Insert: {
          club_id: string
          joined_at?: string
          role?: string
          state?: string
          user_id: string
        }
        Update: {
          club_id?: string
          joined_at?: string
          role?: string
          state?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "club_members_club_id_fkey"
            columns: ["club_id"]
            isOneToOne: false
            referencedRelation: "clubs"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "club_members_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      clubs: {
        Row: {
          campus_id: string
          category: string
          created_at: string
          id: string
          join_mode: string
          name: string
          official: boolean
          seed: boolean
          short: string
          slug: string
          tint: string
        }
        Insert: {
          campus_id: string
          category: string
          created_at?: string
          id?: string
          join_mode?: string
          name: string
          official?: boolean
          seed?: boolean
          short: string
          slug: string
          tint?: string
        }
        Update: {
          campus_id?: string
          category?: string
          created_at?: string
          id?: string
          join_mode?: string
          name?: string
          official?: boolean
          seed?: boolean
          short?: string
          slug?: string
          tint?: string
        }
        Relationships: [
          {
            foreignKeyName: "clubs_campus_id_fkey"
            columns: ["campus_id"]
            isOneToOne: false
            referencedRelation: "campuses"
            referencedColumns: ["id"]
          },
        ]
      }
      profiles: {
        Row: {
          campus_id: string
          created_at: string
          degree: string
          dept: string
          goals: string[]
          interests: string[]
          name: string
          photo_path: string | null
          user_id: string
          username: string
          year: string
        }
        Insert: {
          campus_id: string
          created_at?: string
          degree: string
          dept: string
          goals?: string[]
          interests?: string[]
          name: string
          photo_path?: string | null
          user_id: string
          username: string
          year: string
        }
        Update: {
          campus_id?: string
          created_at?: string
          degree?: string
          dept?: string
          goals?: string[]
          interests?: string[]
          name?: string
          photo_path?: string | null
          user_id?: string
          username?: string
          year?: string
        }
        Relationships: [
          {
            foreignKeyName: "profiles_campus_id_fkey"
            columns: ["campus_id"]
            isOneToOne: false
            referencedRelation: "campuses"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "profiles_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: true
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      reports: {
        Row: {
          campus_id: string | null
          created_at: string
          id: string
          note: string | null
          reason: string
          reporter_id: string
          target_id: string
          target_kind: string
        }
        Insert: {
          campus_id?: string | null
          created_at?: string
          id?: string
          note?: string | null
          reason: string
          reporter_id: string
          target_id: string
          target_kind: string
        }
        Update: {
          campus_id?: string | null
          created_at?: string
          id?: string
          note?: string | null
          reason?: string
          reporter_id?: string
          target_id?: string
          target_kind?: string
        }
        Relationships: [
          {
            foreignKeyName: "reports_campus_id_fkey"
            columns: ["campus_id"]
            isOneToOne: false
            referencedRelation: "campuses"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "reports_reporter_id_fkey"
            columns: ["reporter_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      staff_members: {
        Row: {
          active: boolean
          brand_id: string | null
          campus_id: string | null
          club_id: string | null
          created_at: string
          name: string
          role: string
          user_id: string
          vendor_id: string | null
        }
        Insert: {
          active?: boolean
          brand_id?: string | null
          campus_id?: string | null
          club_id?: string | null
          created_at?: string
          name: string
          role: string
          user_id: string
          vendor_id?: string | null
        }
        Update: {
          active?: boolean
          brand_id?: string | null
          campus_id?: string | null
          club_id?: string | null
          created_at?: string
          name?: string
          role?: string
          user_id?: string
          vendor_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "staff_members_campus_id_fkey"
            columns: ["campus_id"]
            isOneToOne: false
            referencedRelation: "campuses"
            referencedColumns: ["id"]
          },
        ]
      }
      strikes: {
        Row: {
          appealed_at: string | null
          created_at: string
          expires_at: string
          id: string
          reason: string
          revoked_at: string | null
          rule: number | null
          source_id: string | null
          source_kind: string | null
          user_id: string
        }
        Insert: {
          appealed_at?: string | null
          created_at?: string
          expires_at?: string
          id?: string
          reason: string
          revoked_at?: string | null
          rule?: number | null
          source_id?: string | null
          source_kind?: string | null
          user_id: string
        }
        Update: {
          appealed_at?: string | null
          created_at?: string
          expires_at?: string
          id?: string
          reason?: string
          revoked_at?: string | null
          rule?: number | null
          source_id?: string | null
          source_kind?: string | null
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "strikes_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      user_private: {
        Row: {
          dob: string
          user_id: string
        }
        Insert: {
          dob: string
          user_id: string
        }
        Update: {
          dob?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "user_private_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: true
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      users: {
        Row: {
          campus_id: string | null
          created_at: string
          follow_notices: boolean
          id: string
          karma: number
          onboarding: string
          verified_status: string
        }
        Insert: {
          campus_id?: string | null
          created_at?: string
          follow_notices?: boolean
          id: string
          karma?: number
          onboarding?: string
          verified_status?: string
        }
        Update: {
          campus_id?: string | null
          created_at?: string
          follow_notices?: boolean
          id?: string
          karma?: number
          onboarding?: string
          verified_status?: string
        }
        Relationships: [
          {
            foreignKeyName: "users_campus_id_fkey"
            columns: ["campus_id"]
            isOneToOne: false
            referencedRelation: "campuses"
            referencedColumns: ["id"]
          },
        ]
      }
      verifications: {
        Row: {
          created_at: string
          id: string
          id_image_path: string | null
          method: string
          purge_after: string | null
          purged_at: string | null
          reject_reason: string | null
          reviewed_at: string | null
          reviewer: string | null
          status: string
          user_id: string
        }
        Insert: {
          created_at?: string
          id?: string
          id_image_path?: string | null
          method: string
          purge_after?: string | null
          purged_at?: string | null
          reject_reason?: string | null
          reviewed_at?: string | null
          reviewer?: string | null
          status?: string
          user_id: string
        }
        Update: {
          created_at?: string
          id?: string
          id_image_path?: string | null
          method?: string
          purge_after?: string | null
          purged_at?: string | null
          reject_reason?: string | null
          reviewed_at?: string | null
          reviewer?: string | null
          status?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "verifications_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      waitlist_requests: {
        Row: {
          college_key: string
          college_name: string
          created_at: string
          user_id: string
        }
        Insert: {
          college_key: string
          college_name: string
          created_at?: string
          user_id: string
        }
        Update: {
          college_key?: string
          college_name?: string
          created_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "waitlist_requests_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
    }
    Views: {
      [_ in never]: never
    }
    Functions: {
      accept_guidelines: { Args: never; Returns: undefined }
      id_photos_due_for_purge: {
        Args: never
        Returns: {
          path: string
          verification_id: string
        }[]
      }
      is_username_free: { Args: { p_username: string }; Returns: boolean }
      list_my_campus_clubs: {
        Args: never
        Returns: {
          category: string
          id: string
          join_mode: string
          members: number
          name: string
          official: boolean
          short: string
          tint: string
        }[]
      }
      mark_id_photo_purged: {
        Args: { p_verification: string }
        Returns: undefined
      }
      ops_decide_verification: {
        Args: { p_approve: boolean; p_reason?: string; p_verification: string }
        Returns: undefined
      }
      request_waitlist: {
        Args: { p_college: string }
        Returns: {
          college: string
          count: number
          target: number
        }[]
      }
      save_interests: {
        Args: { p_goals: string[]; p_interests: string[] }
        Returns: undefined
      }
      save_profile: {
        Args: {
          p_degree: string
          p_dept: string
          p_dob: string
          p_name: string
          p_username: string
          p_year: string
        }
        Returns: string
      }
      select_campus: { Args: { p_campus: string }; Returns: undefined }
      set_club_membership: {
        Args: { p_club: string; p_join: boolean }
        Returns: string
      }
      set_follow_notices: { Args: { p_follow: boolean }; Returns: undefined }
      start_email_verification: {
        Args: { p_code: string; p_local: string; p_user: string }
        Returns: string
      }
      submit_id_verification: { Args: { p_path: string }; Returns: undefined }
      verify_email_code: { Args: { p_code: string }; Returns: string }
    }
    Enums: {
      [_ in never]: never
    }
    CompositeTypes: {
      [_ in never]: never
    }
  }
}

type DatabaseWithoutInternals = Omit<Database, "__InternalSupabase">

type DefaultSchema = DatabaseWithoutInternals[Extract<keyof Database, "public">]

export type Tables<
  DefaultSchemaTableNameOrOptions extends
    | keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
        DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
      DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])[TableName] extends {
      Row: infer R
    }
    ? R
    : never
  : DefaultSchemaTableNameOrOptions extends keyof (DefaultSchema["Tables"] &
        DefaultSchema["Views"])
    ? (DefaultSchema["Tables"] &
        DefaultSchema["Views"])[DefaultSchemaTableNameOrOptions] extends {
        Row: infer R
      }
      ? R
      : never
    : never

export type TablesInsert<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Insert: infer I
    }
    ? I
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Insert: infer I
      }
      ? I
      : never
    : never

export type TablesUpdate<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Update: infer U
    }
    ? U
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Update: infer U
      }
      ? U
      : never
    : never

export type Enums<
  DefaultSchemaEnumNameOrOptions extends
    | keyof DefaultSchema["Enums"]
    | { schema: keyof DatabaseWithoutInternals },
  EnumName extends (DefaultSchemaEnumNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"]
    : never) = never,
> = DefaultSchemaEnumNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"][EnumName]
  : DefaultSchemaEnumNameOrOptions extends keyof DefaultSchema["Enums"]
    ? DefaultSchema["Enums"][DefaultSchemaEnumNameOrOptions]
    : never

export type CompositeTypes<
  PublicCompositeTypeNameOrOptions extends
    | keyof DefaultSchema["CompositeTypes"]
    | { schema: keyof DatabaseWithoutInternals },
  CompositeTypeName extends (PublicCompositeTypeNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"]
    : never) = never,
> = PublicCompositeTypeNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"][CompositeTypeName]
  : PublicCompositeTypeNameOrOptions extends keyof DefaultSchema["CompositeTypes"]
    ? DefaultSchema["CompositeTypes"][PublicCompositeTypeNameOrOptions]
    : never

export const Constants = {
  public: {
    Enums: {},
  },
} as const
