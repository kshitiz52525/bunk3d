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
      anon_blocks: {
        Row: {
          blocked_id: string
          blocker_id: string
          created_at: string
          id: string
          target_id: string
          target_kind: string
        }
        Insert: {
          blocked_id: string
          blocker_id: string
          created_at?: string
          id?: string
          target_id: string
          target_kind: string
        }
        Update: {
          blocked_id?: string
          blocker_id?: string
          created_at?: string
          id?: string
          target_id?: string
          target_kind?: string
        }
        Relationships: [
          {
            foreignKeyName: "anon_blocks_blocked_id_fkey"
            columns: ["blocked_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "anon_blocks_blocker_id_fkey"
            columns: ["blocker_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      appeals: {
        Row: {
          created_at: string
          decided_at: string | null
          decided_by: string | null
          id: string
          status: string
          strike_id: string
          user_id: string
        }
        Insert: {
          created_at?: string
          decided_at?: string | null
          decided_by?: string | null
          id?: string
          status?: string
          strike_id: string
          user_id: string
        }
        Update: {
          created_at?: string
          decided_at?: string | null
          decided_by?: string | null
          id?: string
          status?: string
          strike_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "appeals_strike_id_fkey"
            columns: ["strike_id"]
            isOneToOne: true
            referencedRelation: "strikes"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "appeals_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      applications: {
        Row: {
          applied_at: string
          availability: string
          change_request: string | null
          fee_paise: number
          fee_rate_bp: number
          gig_id: string
          gst_paise: number
          id: string
          kind: string
          paid_at: string | null
          pay_paise: number
          pitch: string
          portfolio_ids: string[]
          rejected_at: string | null
          rejection_reason: string | null
          revisions_used: number
          scope_accepted_at: string
          scope_text: string
          selected_at: string | null
          status: string
          student_id: string
          submitted_at: string | null
          take_home_paise: number
          waived_paise: number
        }
        Insert: {
          applied_at?: string
          availability: string
          change_request?: string | null
          fee_paise: number
          fee_rate_bp: number
          gig_id: string
          gst_paise: number
          id?: string
          kind: string
          paid_at?: string | null
          pay_paise: number
          pitch?: string
          portfolio_ids?: string[]
          rejected_at?: string | null
          rejection_reason?: string | null
          revisions_used?: number
          scope_accepted_at: string
          scope_text: string
          selected_at?: string | null
          status?: string
          student_id: string
          submitted_at?: string | null
          take_home_paise: number
          waived_paise: number
        }
        Update: {
          applied_at?: string
          availability?: string
          change_request?: string | null
          fee_paise?: number
          fee_rate_bp?: number
          gig_id?: string
          gst_paise?: number
          id?: string
          kind?: string
          paid_at?: string | null
          pay_paise?: number
          pitch?: string
          portfolio_ids?: string[]
          rejected_at?: string | null
          rejection_reason?: string | null
          revisions_used?: number
          scope_accepted_at?: string
          scope_text?: string
          selected_at?: string | null
          status?: string
          student_id?: string
          submitted_at?: string | null
          take_home_paise?: number
          waived_paise?: number
        }
        Relationships: [
          {
            foreignKeyName: "applications_gig_id_fkey"
            columns: ["gig_id"]
            isOneToOne: false
            referencedRelation: "gigs"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "applications_student_id_fkey"
            columns: ["student_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      attendance_marks: {
        Row: {
          class_id: string
          mark: string
          on_date: string
          subject_id: string
          user_id: string
        }
        Insert: {
          class_id: string
          mark: string
          on_date: string
          subject_id: string
          user_id: string
        }
        Update: {
          class_id?: string
          mark?: string
          on_date?: string
          subject_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "attendance_marks_subject_id_fkey"
            columns: ["subject_id"]
            isOneToOne: false
            referencedRelation: "subjects"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "attendance_marks_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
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
      brands: {
        Row: {
          created_at: string
          id: string
          label: string
          name: string
          seed: boolean
          short: string
          verified: boolean
        }
        Insert: {
          created_at?: string
          id?: string
          label?: string
          name: string
          seed?: boolean
          short: string
          verified?: boolean
        }
        Update: {
          created_at?: string
          id?: string
          label?: string
          name?: string
          seed?: boolean
          short?: string
          verified?: boolean
        }
        Relationships: []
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
          lat: number | null
          lng: number | null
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
          lat?: number | null
          lng?: number | null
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
          lat?: number | null
          lng?: number | null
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
      certificates: {
        Row: {
          event_id: string
          id: string
          issued_at: string
          issued_by: string
          seed: boolean
          title: string
          user_id: string
          verify_code: string
        }
        Insert: {
          event_id: string
          id?: string
          issued_at?: string
          issued_by: string
          seed?: boolean
          title: string
          user_id: string
          verify_code: string
        }
        Update: {
          event_id?: string
          id?: string
          issued_at?: string
          issued_by?: string
          seed?: boolean
          title?: string
          user_id?: string
          verify_code?: string
        }
        Relationships: [
          {
            foreignKeyName: "certificates_event_id_fkey"
            columns: ["event_id"]
            isOneToOne: false
            referencedRelation: "events"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "certificates_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      checkins: {
        Row: {
          event_id: string
          scanned_at: string
          scanned_by: string | null
          synced_at: string
          ticket_id: string
        }
        Insert: {
          event_id: string
          scanned_at: string
          scanned_by?: string | null
          synced_at?: string
          ticket_id: string
        }
        Update: {
          event_id?: string
          scanned_at?: string
          scanned_by?: string | null
          synced_at?: string
          ticket_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "checkins_event_id_fkey"
            columns: ["event_id"]
            isOneToOne: false
            referencedRelation: "events"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "checkins_ticket_id_fkey"
            columns: ["ticket_id"]
            isOneToOne: true
            referencedRelation: "tickets"
            referencedColumns: ["id"]
          },
        ]
      }
      close_connections: {
        Row: {
          friend_id: string
          owner_id: string
        }
        Insert: {
          friend_id: string
          owner_id: string
        }
        Update: {
          friend_id?: string
          owner_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "close_connections_friend_id_fkey"
            columns: ["friend_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "close_connections_owner_id_fkey"
            columns: ["owner_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      club_channel_reads: {
        Row: {
          channel_id: string
          last_read_at: string | null
          posted: boolean
          user_id: string
        }
        Insert: {
          channel_id: string
          last_read_at?: string | null
          posted?: boolean
          user_id: string
        }
        Update: {
          channel_id?: string
          last_read_at?: string | null
          posted?: boolean
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "club_channel_reads_channel_id_fkey"
            columns: ["channel_id"]
            isOneToOne: false
            referencedRelation: "club_channels"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "club_channel_reads_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      club_channels: {
        Row: {
          admin_only: boolean
          club_id: string
          created_at: string
          id: string
          last_message_at: string | null
          pinned_by: string | null
          pinned_text: string | null
          slug: string
        }
        Insert: {
          admin_only?: boolean
          club_id: string
          created_at?: string
          id?: string
          last_message_at?: string | null
          pinned_by?: string | null
          pinned_text?: string | null
          slug: string
        }
        Update: {
          admin_only?: boolean
          club_id?: string
          created_at?: string
          id?: string
          last_message_at?: string | null
          pinned_by?: string | null
          pinned_text?: string | null
          slug?: string
        }
        Relationships: [
          {
            foreignKeyName: "club_channels_club_id_fkey"
            columns: ["club_id"]
            isOneToOne: false
            referencedRelation: "clubs"
            referencedColumns: ["id"]
          },
        ]
      }
      club_members: {
        Row: {
          chat_muted: boolean
          club_id: string
          joined_at: string
          role: string
          state: string
          user_id: string
        }
        Insert: {
          chat_muted?: boolean
          club_id: string
          joined_at?: string
          role?: string
          state?: string
          user_id: string
        }
        Update: {
          chat_muted?: boolean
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
      club_messages: {
        Row: {
          body: string
          channel_id: string
          created_at: string
          id: string
          sender_id: string
        }
        Insert: {
          body: string
          channel_id: string
          created_at?: string
          id?: string
          sender_id: string
        }
        Update: {
          body?: string
          channel_id?: string
          created_at?: string
          id?: string
          sender_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "club_messages_channel_id_fkey"
            columns: ["channel_id"]
            isOneToOne: false
            referencedRelation: "club_channels"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "club_messages_sender_id_fkey"
            columns: ["sender_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      club_posts: {
        Row: {
          body: string
          club_id: string
          created_at: string
          event_id: string | null
          id: string
          posted_by: string | null
          posted_by_name: string
          posted_by_role: string
          seed: boolean
        }
        Insert: {
          body: string
          club_id: string
          created_at?: string
          event_id?: string | null
          id?: string
          posted_by?: string | null
          posted_by_name: string
          posted_by_role: string
          seed?: boolean
        }
        Update: {
          body?: string
          club_id?: string
          created_at?: string
          event_id?: string | null
          id?: string
          posted_by?: string | null
          posted_by_name?: string
          posted_by_role?: string
          seed?: boolean
        }
        Relationships: [
          {
            foreignKeyName: "club_posts_club_id_fkey"
            columns: ["club_id"]
            isOneToOne: false
            referencedRelation: "clubs"
            referencedColumns: ["id"]
          },
        ]
      }
      club_task_questions: {
        Row: {
          body: string
          created_at: string
          id: string
          task_id: string
          user_id: string
        }
        Insert: {
          body: string
          created_at?: string
          id?: string
          task_id: string
          user_id: string
        }
        Update: {
          body?: string
          created_at?: string
          id?: string
          task_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "club_task_questions_task_id_fkey"
            columns: ["task_id"]
            isOneToOne: false
            referencedRelation: "club_tasks"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "club_task_questions_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      club_tasks: {
        Row: {
          accepted_at: string | null
          approved_at: string | null
          assignee_id: string
          attachments: string[]
          club_id: string
          created_at: string
          created_by: string | null
          deliverables: string[]
          due_at: string
          fee_paise: number | null
          fee_rate_bp: number | null
          from_name: string
          gig_id: string | null
          gst_paise: number | null
          id: string
          pay_paise: number | null
          reviewer_name: string
          revision_by: string | null
          revision_text: string | null
          reward_kind: string
          seed: boolean
          shift: string | null
          status: string
          submitted_at: string | null
          take_home_paise: number | null
          title: string
          waived_paise: number | null
          xp: number | null
        }
        Insert: {
          accepted_at?: string | null
          approved_at?: string | null
          assignee_id: string
          attachments?: string[]
          club_id: string
          created_at?: string
          created_by?: string | null
          deliverables?: string[]
          due_at: string
          fee_paise?: number | null
          fee_rate_bp?: number | null
          from_name: string
          gig_id?: string | null
          gst_paise?: number | null
          id?: string
          pay_paise?: number | null
          reviewer_name: string
          revision_by?: string | null
          revision_text?: string | null
          reward_kind: string
          seed?: boolean
          shift?: string | null
          status?: string
          submitted_at?: string | null
          take_home_paise?: number | null
          title: string
          waived_paise?: number | null
          xp?: number | null
        }
        Update: {
          accepted_at?: string | null
          approved_at?: string | null
          assignee_id?: string
          attachments?: string[]
          club_id?: string
          created_at?: string
          created_by?: string | null
          deliverables?: string[]
          due_at?: string
          fee_paise?: number | null
          fee_rate_bp?: number | null
          from_name?: string
          gig_id?: string | null
          gst_paise?: number | null
          id?: string
          pay_paise?: number | null
          reviewer_name?: string
          revision_by?: string | null
          revision_text?: string | null
          reward_kind?: string
          seed?: boolean
          shift?: string | null
          status?: string
          submitted_at?: string | null
          take_home_paise?: number | null
          title?: string
          waived_paise?: number | null
          xp?: number | null
        }
        Relationships: [
          {
            foreignKeyName: "club_tasks_assignee_id_fkey"
            columns: ["assignee_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "club_tasks_club_id_fkey"
            columns: ["club_id"]
            isOneToOne: false
            referencedRelation: "clubs"
            referencedColumns: ["id"]
          },
        ]
      }
      club_xp: {
        Row: {
          at: string
          club_id: string
          id: number
          source_id: string
          source_kind: string
          xp: number
        }
        Insert: {
          at?: string
          club_id: string
          id?: never
          source_id: string
          source_kind: string
          xp: number
        }
        Update: {
          at?: string
          club_id?: string
          id?: never
          source_id?: string
          source_kind?: string
          xp?: number
        }
        Relationships: [
          {
            foreignKeyName: "club_xp_club_id_fkey"
            columns: ["club_id"]
            isOneToOne: false
            referencedRelation: "clubs"
            referencedColumns: ["id"]
          },
        ]
      }
      clubs: {
        Row: {
          about: string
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
          about?: string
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
          about?: string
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
      comment_votes: {
        Row: {
          comment_id: string
          user_id: string
          value: number
        }
        Insert: {
          comment_id: string
          user_id: string
          value: number
        }
        Update: {
          comment_id?: string
          user_id?: string
          value?: number
        }
        Relationships: [
          {
            foreignKeyName: "comment_votes_comment_id_fkey"
            columns: ["comment_id"]
            isOneToOne: false
            referencedRelation: "comments"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "comment_votes_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      comments: {
        Row: {
          author_id: string
          body: string
          created_at: string
          id: string
          is_anon: boolean
          parent_id: string | null
          post_id: string
          score: number
          seed: boolean
          status: string
          under_review: boolean
        }
        Insert: {
          author_id: string
          body: string
          created_at?: string
          id?: string
          is_anon?: boolean
          parent_id?: string | null
          post_id: string
          score?: number
          seed?: boolean
          status?: string
          under_review?: boolean
        }
        Update: {
          author_id?: string
          body?: string
          created_at?: string
          id?: string
          is_anon?: boolean
          parent_id?: string | null
          post_id?: string
          score?: number
          seed?: boolean
          status?: string
          under_review?: boolean
        }
        Relationships: [
          {
            foreignKeyName: "comments_author_id_fkey"
            columns: ["author_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "comments_parent_id_fkey"
            columns: ["parent_id"]
            isOneToOne: false
            referencedRelation: "comments"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "comments_post_id_fkey"
            columns: ["post_id"]
            isOneToOne: false
            referencedRelation: "posts"
            referencedColumns: ["id"]
          },
        ]
      }
      communities: {
        Row: {
          created_at: string
          id: string
          name: string
          seed: boolean
          slug: string
          tags: string[]
          tint: string
        }
        Insert: {
          created_at?: string
          id?: string
          name: string
          seed?: boolean
          slug: string
          tags: string[]
          tint?: string
        }
        Update: {
          created_at?: string
          id?: string
          name?: string
          seed?: boolean
          slug?: string
          tags?: string[]
          tint?: string
        }
        Relationships: []
      }
      community_members: {
        Row: {
          community_id: string
          joined_at: string
          user_id: string
        }
        Insert: {
          community_id: string
          joined_at?: string
          user_id: string
        }
        Update: {
          community_id?: string
          joined_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "community_members_community_id_fkey"
            columns: ["community_id"]
            isOneToOne: false
            referencedRelation: "communities"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "community_members_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      deadline_confirmations: {
        Row: {
          created_at: string
          deadline_id: string
          user_id: string
        }
        Insert: {
          created_at?: string
          deadline_id: string
          user_id: string
        }
        Update: {
          created_at?: string
          deadline_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "deadline_confirmations_deadline_id_fkey"
            columns: ["deadline_id"]
            isOneToOne: false
            referencedRelation: "deadlines"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "deadline_confirmations_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      deadlines: {
        Row: {
          branch: string
          campus_id: string
          created_at: string
          created_by: string | null
          due_at: string
          id: string
          meta: string
          seed: boolean
          study_year: number
          title: string
          type: string
        }
        Insert: {
          branch: string
          campus_id: string
          created_at?: string
          created_by?: string | null
          due_at: string
          id?: string
          meta?: string
          seed?: boolean
          study_year: number
          title: string
          type: string
        }
        Update: {
          branch?: string
          campus_id?: string
          created_at?: string
          created_by?: string | null
          due_at?: string
          id?: string
          meta?: string
          seed?: boolean
          study_year?: number
          title?: string
          type?: string
        }
        Relationships: [
          {
            foreignKeyName: "deadlines_campus_id_fkey"
            columns: ["campus_id"]
            isOneToOne: false
            referencedRelation: "campuses"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "deadlines_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      disputes: {
        Row: {
          amount_paise: number
          application_id: string
          attachments: string[]
          awarded_paise: number | null
          code: string
          decided_at: string | null
          decided_by: string | null
          decision_note: string | null
          evidence_sent_at: string | null
          id: string
          opened_at: string
          rejected_at: string
          rejection_reason: string
          statement: string
          student_id: string
        }
        Insert: {
          amount_paise: number
          application_id: string
          attachments?: string[]
          awarded_paise?: number | null
          code: string
          decided_at?: string | null
          decided_by?: string | null
          decision_note?: string | null
          evidence_sent_at?: string | null
          id?: string
          opened_at?: string
          rejected_at: string
          rejection_reason: string
          statement?: string
          student_id: string
        }
        Update: {
          amount_paise?: number
          application_id?: string
          attachments?: string[]
          awarded_paise?: number | null
          code?: string
          decided_at?: string | null
          decided_by?: string | null
          decision_note?: string | null
          evidence_sent_at?: string | null
          id?: string
          opened_at?: string
          rejected_at?: string
          rejection_reason?: string
          statement?: string
          student_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "disputes_application_id_fkey"
            columns: ["application_id"]
            isOneToOne: true
            referencedRelation: "applications"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "disputes_student_id_fkey"
            columns: ["student_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      dm_chat_members: {
        Row: {
          chat_id: string
          last_read_at: string | null
          muted: boolean
          user_id: string
        }
        Insert: {
          chat_id: string
          last_read_at?: string | null
          muted?: boolean
          user_id: string
        }
        Update: {
          chat_id?: string
          last_read_at?: string | null
          muted?: boolean
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "dm_chat_members_chat_id_fkey"
            columns: ["chat_id"]
            isOneToOne: false
            referencedRelation: "dm_chats"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "dm_chat_members_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      dm_chats: {
        Row: {
          created_at: string
          id: string
          last_message_at: string | null
          requester: string | null
          seed: boolean
          status: string
          user_high: string
          user_low: string
        }
        Insert: {
          created_at?: string
          id?: string
          last_message_at?: string | null
          requester?: string | null
          seed?: boolean
          status?: string
          user_high: string
          user_low: string
        }
        Update: {
          created_at?: string
          id?: string
          last_message_at?: string | null
          requester?: string | null
          seed?: boolean
          status?: string
          user_high?: string
          user_low?: string
        }
        Relationships: [
          {
            foreignKeyName: "dm_chats_requester_fkey"
            columns: ["requester"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "dm_chats_user_high_fkey"
            columns: ["user_high"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "dm_chats_user_low_fkey"
            columns: ["user_low"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      dm_messages: {
        Row: {
          body: string | null
          chat_id: string
          created_at: string
          id: string
          kind: string
          media_id: string | null
          photo_name: string | null
          post_id: string | null
          read_at: string | null
          seed: boolean
          sender_id: string
        }
        Insert: {
          body?: string | null
          chat_id: string
          created_at?: string
          id?: string
          kind?: string
          media_id?: string | null
          photo_name?: string | null
          post_id?: string | null
          read_at?: string | null
          seed?: boolean
          sender_id: string
        }
        Update: {
          body?: string | null
          chat_id?: string
          created_at?: string
          id?: string
          kind?: string
          media_id?: string | null
          photo_name?: string | null
          post_id?: string | null
          read_at?: string | null
          seed?: boolean
          sender_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "dm_messages_chat_id_fkey"
            columns: ["chat_id"]
            isOneToOne: false
            referencedRelation: "dm_chats"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "dm_messages_sender_id_fkey"
            columns: ["sender_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      dm_prefs: {
        Row: {
          read_receipts: boolean
          user_id: string
        }
        Insert: {
          read_receipts?: boolean
          user_id: string
        }
        Update: {
          read_receipts?: boolean
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "dm_prefs_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: true
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      dm_request_log: {
        Row: {
          id: number
          sender_id: string
          sent_at: string
        }
        Insert: {
          id?: never
          sender_id: string
          sent_at?: string
        }
        Update: {
          id?: never
          sender_id?: string
          sent_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "dm_request_log_sender_id_fkey"
            columns: ["sender_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      earnings: {
        Row: {
          application_id: string | null
          approved_at: string | null
          estimated_at: string
          fee_locked_at: string
          fee_paise: number
          fee_rate_bp: number
          gig_id: string
          gross_paise: number
          gst_paise: number
          hold_ends_at: string
          id: string
          kind: string
          net_paise: number
          paid_at: string | null
          payable_at: string | null
          payer_name: string
          pending_at: string
          processing_at: string | null
          ref: string
          release_txn: string | null
          seed: boolean
          stage: string
          student_id: string
          tds_paise: number
          title: string
          withdrawn_paise: number
        }
        Insert: {
          application_id?: string | null
          approved_at?: string | null
          estimated_at: string
          fee_locked_at: string
          fee_paise: number
          fee_rate_bp: number
          gig_id: string
          gross_paise: number
          gst_paise: number
          hold_ends_at: string
          id?: string
          kind: string
          net_paise: number
          paid_at?: string | null
          payable_at?: string | null
          payer_name: string
          pending_at: string
          processing_at?: string | null
          ref: string
          release_txn?: string | null
          seed?: boolean
          stage?: string
          student_id: string
          tds_paise?: number
          title: string
          withdrawn_paise?: number
        }
        Update: {
          application_id?: string | null
          approved_at?: string | null
          estimated_at?: string
          fee_locked_at?: string
          fee_paise?: number
          fee_rate_bp?: number
          gig_id?: string
          gross_paise?: number
          gst_paise?: number
          hold_ends_at?: string
          id?: string
          kind?: string
          net_paise?: number
          paid_at?: string | null
          payable_at?: string | null
          payer_name?: string
          pending_at?: string
          processing_at?: string | null
          ref?: string
          release_txn?: string | null
          seed?: boolean
          stage?: string
          student_id?: string
          tds_paise?: number
          title?: string
          withdrawn_paise?: number
        }
        Relationships: [
          {
            foreignKeyName: "earnings_application_id_fkey"
            columns: ["application_id"]
            isOneToOne: true
            referencedRelation: "applications"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "earnings_gig_id_fkey"
            columns: ["gig_id"]
            isOneToOne: false
            referencedRelation: "gigs"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "earnings_student_id_fkey"
            columns: ["student_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      event_placements: {
        Row: {
          event_id: string
          members_label: string
          place: number
          position: number
          project: string | null
          team_name: string
          ticket_ids: string[]
        }
        Insert: {
          event_id: string
          members_label?: string
          place: number
          position: number
          project?: string | null
          team_name: string
          ticket_ids?: string[]
        }
        Update: {
          event_id?: string
          members_label?: string
          place?: number
          position?: number
          project?: string | null
          team_name?: string
          ticket_ids?: string[]
        }
        Relationships: [
          {
            foreignKeyName: "event_placements_event_id_fkey"
            columns: ["event_id"]
            isOneToOne: false
            referencedRelation: "events"
            referencedColumns: ["id"]
          },
        ]
      }
      event_ratings: {
        Row: {
          event_id: string
          stars: number
          user_id: string
        }
        Insert: {
          event_id: string
          stars: number
          user_id: string
        }
        Update: {
          event_id?: string
          stars?: number
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "event_ratings_event_id_fkey"
            columns: ["event_id"]
            isOneToOne: false
            referencedRelation: "events"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "event_ratings_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      event_waitlist: {
        Row: {
          event_id: string
          hold_until: string | null
          joined_at: string
          offered_at: string | null
          user_id: string
        }
        Insert: {
          event_id: string
          hold_until?: string | null
          joined_at?: string
          offered_at?: string | null
          user_id: string
        }
        Update: {
          event_id?: string
          hold_until?: string | null
          joined_at?: string
          offered_at?: string | null
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "event_waitlist_event_id_fkey"
            columns: ["event_id"]
            isOneToOne: false
            referencedRelation: "events"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "event_waitlist_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      events: {
        Row: {
          campus_id: string
          cancelled_at: string | null
          capacity: number | null
          category: string
          certificate_title: string | null
          created_at: string
          created_by: string | null
          description: string
          doors_at: string
          ends_at: string
          host_club_id: string | null
          host_name: string
          host_verified: boolean
          id: string
          price_paise: number | null
          results_of_teams: number | null
          results_published_at: string | null
          rsvp_by: string
          rules: string
          seed: boolean
          signed_by: string | null
          starts_at: string
          team_event: boolean
          tint: string
          title: string
          venue: string
        }
        Insert: {
          campus_id: string
          cancelled_at?: string | null
          capacity?: number | null
          category: string
          certificate_title?: string | null
          created_at?: string
          created_by?: string | null
          description?: string
          doors_at: string
          ends_at: string
          host_club_id?: string | null
          host_name: string
          host_verified?: boolean
          id?: string
          price_paise?: number | null
          results_of_teams?: number | null
          results_published_at?: string | null
          rsvp_by: string
          rules?: string
          seed?: boolean
          signed_by?: string | null
          starts_at: string
          team_event?: boolean
          tint?: string
          title: string
          venue: string
        }
        Update: {
          campus_id?: string
          cancelled_at?: string | null
          capacity?: number | null
          category?: string
          certificate_title?: string | null
          created_at?: string
          created_by?: string | null
          description?: string
          doors_at?: string
          ends_at?: string
          host_club_id?: string | null
          host_name?: string
          host_verified?: boolean
          id?: string
          price_paise?: number | null
          results_of_teams?: number | null
          results_published_at?: string | null
          rsvp_by?: string
          rules?: string
          seed?: boolean
          signed_by?: string | null
          starts_at?: string
          team_event?: boolean
          tint?: string
          title?: string
          venue?: string
        }
        Relationships: [
          {
            foreignKeyName: "events_campus_id_fkey"
            columns: ["campus_id"]
            isOneToOne: false
            referencedRelation: "campuses"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "events_host_club_id_fkey"
            columns: ["host_club_id"]
            isOneToOne: false
            referencedRelation: "clubs"
            referencedColumns: ["id"]
          },
        ]
      }
      gig_campuses: {
        Row: {
          campus_id: string
          gig_id: string
        }
        Insert: {
          campus_id: string
          gig_id: string
        }
        Update: {
          campus_id?: string
          gig_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "gig_campuses_campus_id_fkey"
            columns: ["campus_id"]
            isOneToOne: false
            referencedRelation: "campuses"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "gig_campuses_gig_id_fkey"
            columns: ["gig_id"]
            isOneToOne: false
            referencedRelation: "gigs"
            referencedColumns: ["id"]
          },
        ]
      }
      gigs: {
        Row: {
          availability_question: string | null
          brand_id: string | null
          brief_files: Json
          cat: string
          chips: string[]
          claimed_facts: Json
          club_id: string | null
          created_at: string
          deliverables: string[]
          due_at: string | null
          id: string
          kind: string
          milestones: string[]
          paid_when: string
          pay_paise: number
          pay_unit: string | null
          payer_label: string
          payer_name: string
          payer_short: string
          payer_verified: boolean
          reviewer_name: string
          reviewer_role: string
          scope_note: string | null
          seed: boolean
          slots_total: number | null
          sponsored: boolean
          status: string
          tag: string | null
          title: string
        }
        Insert: {
          availability_question?: string | null
          brand_id?: string | null
          brief_files?: Json
          cat: string
          chips?: string[]
          claimed_facts?: Json
          club_id?: string | null
          created_at?: string
          deliverables?: string[]
          due_at?: string | null
          id?: string
          kind: string
          milestones: string[]
          paid_when?: string
          pay_paise: number
          pay_unit?: string | null
          payer_label: string
          payer_name: string
          payer_short: string
          payer_verified?: boolean
          reviewer_name: string
          reviewer_role: string
          scope_note?: string | null
          seed?: boolean
          slots_total?: number | null
          sponsored?: boolean
          status?: string
          tag?: string | null
          title: string
        }
        Update: {
          availability_question?: string | null
          brand_id?: string | null
          brief_files?: Json
          cat?: string
          chips?: string[]
          claimed_facts?: Json
          club_id?: string | null
          created_at?: string
          deliverables?: string[]
          due_at?: string | null
          id?: string
          kind?: string
          milestones?: string[]
          paid_when?: string
          pay_paise?: number
          pay_unit?: string | null
          payer_label?: string
          payer_name?: string
          payer_short?: string
          payer_verified?: boolean
          reviewer_name?: string
          reviewer_role?: string
          scope_note?: string | null
          seed?: boolean
          slots_total?: number | null
          sponsored?: boolean
          status?: string
          tag?: string | null
          title?: string
        }
        Relationships: [
          {
            foreignKeyName: "gigs_brand_id_fkey"
            columns: ["brand_id"]
            isOneToOne: false
            referencedRelation: "brands"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "gigs_club_id_fkey"
            columns: ["club_id"]
            isOneToOne: false
            referencedRelation: "clubs"
            referencedColumns: ["id"]
          },
        ]
      }
      gst_invoices: {
        Row: {
          credit_note_for: string | null
          earning_id: string | null
          gst_paise: number
          id: string
          issued_at: string
          kind: string
          number: string
          student_id: string | null
          taxable_paise: number
          total_paise: number
          withdrawal_id: string | null
        }
        Insert: {
          credit_note_for?: string | null
          earning_id?: string | null
          gst_paise: number
          id?: string
          issued_at?: string
          kind: string
          number: string
          student_id?: string | null
          taxable_paise: number
          total_paise: number
          withdrawal_id?: string | null
        }
        Update: {
          credit_note_for?: string | null
          earning_id?: string | null
          gst_paise?: number
          id?: string
          issued_at?: string
          kind?: string
          number?: string
          student_id?: string | null
          taxable_paise?: number
          total_paise?: number
          withdrawal_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "gst_invoices_credit_note_for_fkey"
            columns: ["credit_note_for"]
            isOneToOne: false
            referencedRelation: "gst_invoices"
            referencedColumns: ["id"]
          },
        ]
      }
      ledger_entries: {
        Row: {
          account: string
          at: string
          credit_paise: number
          debit_paise: number
          id: number
          memo: string
          owner_id: string | null
          reverses: string | null
          txn_id: string
        }
        Insert: {
          account: string
          at?: string
          credit_paise?: number
          debit_paise?: number
          id?: never
          memo: string
          owner_id?: string | null
          reverses?: string | null
          txn_id: string
        }
        Update: {
          account?: string
          at?: string
          credit_paise?: number
          debit_paise?: number
          id?: never
          memo?: string
          owner_id?: string | null
          reverses?: string | null
          txn_id?: string
        }
        Relationships: []
      }
      listings: {
        Row: {
          campus_id: string
          category: string
          condition: string
          created_at: string
          description: string
          id: string
          negotiable: boolean
          photo_count: number
          price_paise: number
          removed_at: string | null
          seed: boolean
          seller_id: string
          sold_at: string | null
          title: string
        }
        Insert: {
          campus_id: string
          category: string
          condition: string
          created_at?: string
          description?: string
          id?: string
          negotiable?: boolean
          photo_count?: number
          price_paise: number
          removed_at?: string | null
          seed?: boolean
          seller_id: string
          sold_at?: string | null
          title: string
        }
        Update: {
          campus_id?: string
          category?: string
          condition?: string
          created_at?: string
          description?: string
          id?: string
          negotiable?: boolean
          photo_count?: number
          price_paise?: number
          removed_at?: string | null
          seed?: boolean
          seller_id?: string
          sold_at?: string | null
          title?: string
        }
        Relationships: [
          {
            foreignKeyName: "listings_campus_id_fkey"
            columns: ["campus_id"]
            isOneToOne: false
            referencedRelation: "campuses"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "listings_seller_id_fkey"
            columns: ["seller_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      live_signals: {
        Row: {
          at: string
          rev: number
          topic: string
          user_id: string
        }
        Insert: {
          at?: string
          rev?: number
          topic: string
          user_id: string
        }
        Update: {
          at?: string
          rev?: number
          topic?: string
          user_id?: string
        }
        Relationships: []
      }
      location_prefs: {
        Row: {
          ghost: boolean
          user_id: string
        }
        Insert: {
          ghost?: boolean
          user_id: string
        }
        Update: {
          ghost?: boolean
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "location_prefs_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: true
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      location_share_viewers: {
        Row: {
          owner_id: string
          viewer_id: string
        }
        Insert: {
          owner_id: string
          viewer_id: string
        }
        Update: {
          owner_id?: string
          viewer_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "location_share_viewers_owner_id_fkey"
            columns: ["owner_id"]
            isOneToOne: false
            referencedRelation: "location_shares"
            referencedColumns: ["owner_id"]
          },
          {
            foreignKeyName: "location_share_viewers_viewer_id_fkey"
            columns: ["viewer_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      location_shares: {
        Row: {
          expires_at: string
          lat: number
          lng: number
          owner_id: string
          started_at: string
        }
        Insert: {
          expires_at: string
          lat: number
          lng: number
          owner_id: string
          started_at?: string
        }
        Update: {
          expires_at?: string
          lat?: number
          lng?: number
          owner_id?: string
          started_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "location_shares_owner_id_fkey"
            columns: ["owner_id"]
            isOneToOne: true
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      meetup_members: {
        Row: {
          decided_at: string | null
          meetup_id: string
          requested_at: string
          state: string
          user_id: string
        }
        Insert: {
          decided_at?: string | null
          meetup_id: string
          requested_at?: string
          state?: string
          user_id: string
        }
        Update: {
          decided_at?: string | null
          meetup_id?: string
          requested_at?: string
          state?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "meetup_members_meetup_id_fkey"
            columns: ["meetup_id"]
            isOneToOne: false
            referencedRelation: "meetups"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "meetup_members_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      meetups: {
        Row: {
          campus_id: string
          cancelled_at: string | null
          created_at: string
          description: string | null
          duration_hours: number
          exact_spot: string
          host_id: string
          id: string
          max_people: number
          seed: boolean
          spot_id: string
          starts_at: string
          title: string
          visibility: string
        }
        Insert: {
          campus_id: string
          cancelled_at?: string | null
          created_at?: string
          description?: string | null
          duration_hours: number
          exact_spot: string
          host_id: string
          id?: string
          max_people: number
          seed?: boolean
          spot_id: string
          starts_at: string
          title: string
          visibility: string
        }
        Update: {
          campus_id?: string
          cancelled_at?: string | null
          created_at?: string
          description?: string | null
          duration_hours?: number
          exact_spot?: string
          host_id?: string
          id?: string
          max_people?: number
          seed?: boolean
          spot_id?: string
          starts_at?: string
          title?: string
          visibility?: string
        }
        Relationships: [
          {
            foreignKeyName: "meetups_campus_id_fkey"
            columns: ["campus_id"]
            isOneToOne: false
            referencedRelation: "campuses"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "meetups_host_id_fkey"
            columns: ["host_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "meetups_spot_id_fkey"
            columns: ["spot_id"]
            isOneToOne: false
            referencedRelation: "spots"
            referencedColumns: ["id"]
          },
        ]
      }
      mod_cases: {
        Row: {
          anon: boolean
          author_id: string | null
          campus_id: string
          decided_at: string | null
          decided_by: string | null
          hidden: boolean
          id: string
          opened_at: string
          source: string
          state: string
          target_id: string
          target_kind: string
        }
        Insert: {
          anon?: boolean
          author_id?: string | null
          campus_id: string
          decided_at?: string | null
          decided_by?: string | null
          hidden?: boolean
          id?: string
          opened_at?: string
          source: string
          state?: string
          target_id: string
          target_kind: string
        }
        Update: {
          anon?: boolean
          author_id?: string | null
          campus_id?: string
          decided_at?: string | null
          decided_by?: string | null
          hidden?: boolean
          id?: string
          opened_at?: string
          source?: string
          state?: string
          target_id?: string
          target_kind?: string
        }
        Relationships: [
          {
            foreignKeyName: "mod_cases_author_id_fkey"
            columns: ["author_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "mod_cases_campus_id_fkey"
            columns: ["campus_id"]
            isOneToOne: false
            referencedRelation: "campuses"
            referencedColumns: ["id"]
          },
        ]
      }
      mod_votes: {
        Row: {
          at: string
          case_id: string
          mod_id: string
          vote: string
        }
        Insert: {
          at?: string
          case_id: string
          mod_id: string
          vote: string
        }
        Update: {
          at?: string
          case_id?: string
          mod_id?: string
          vote?: string
        }
        Relationships: [
          {
            foreignKeyName: "mod_votes_case_id_fkey"
            columns: ["case_id"]
            isOneToOne: false
            referencedRelation: "mod_cases"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "mod_votes_mod_id_fkey"
            columns: ["mod_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      note_files: {
        Row: {
          mime: string
          note_id: string
          path: string
          position: number
          size_bytes: number
        }
        Insert: {
          mime: string
          note_id: string
          path: string
          position: number
          size_bytes: number
        }
        Update: {
          mime?: string
          note_id?: string
          path?: string
          position?: number
          size_bytes?: number
        }
        Relationships: [
          {
            foreignKeyName: "note_files_note_id_fkey"
            columns: ["note_id"]
            isOneToOne: false
            referencedRelation: "notes"
            referencedColumns: ["id"]
          },
        ]
      }
      note_saves: {
        Row: {
          created_at: string
          note_id: string
          user_id: string
        }
        Insert: {
          created_at?: string
          note_id: string
          user_id: string
        }
        Update: {
          created_at?: string
          note_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "note_saves_note_id_fkey"
            columns: ["note_id"]
            isOneToOne: false
            referencedRelation: "notes"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "note_saves_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      note_upvotes: {
        Row: {
          created_at: string
          note_id: string
          user_id: string
        }
        Insert: {
          created_at?: string
          note_id: string
          user_id: string
        }
        Update: {
          created_at?: string
          note_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "note_upvotes_note_id_fkey"
            columns: ["note_id"]
            isOneToOne: false
            referencedRelation: "notes"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "note_upvotes_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      note_views: {
        Row: {
          note_id: string
          user_id: string
        }
        Insert: {
          note_id: string
          user_id: string
        }
        Update: {
          note_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "note_views_note_id_fkey"
            columns: ["note_id"]
            isOneToOne: false
            referencedRelation: "notes"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "note_views_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      notes: {
        Row: {
          author_id: string | null
          campus_id: string
          created_at: string
          exam_label: string | null
          exam_year: number | null
          file_kind: string
          id: string
          is_anon: boolean
          kind: string
          pages: number
          preview: Json
          rights_confirmed: boolean
          saves: number
          seed: boolean
          sem: number | null
          status: string
          subject_id: string
          title: string
          unit: number | null
          upvotes: number
          views: number
        }
        Insert: {
          author_id?: string | null
          campus_id: string
          created_at?: string
          exam_label?: string | null
          exam_year?: number | null
          file_kind: string
          id?: string
          is_anon?: boolean
          kind: string
          pages?: number
          preview?: Json
          rights_confirmed: boolean
          saves?: number
          seed?: boolean
          sem?: number | null
          status?: string
          subject_id: string
          title: string
          unit?: number | null
          upvotes?: number
          views?: number
        }
        Update: {
          author_id?: string | null
          campus_id?: string
          created_at?: string
          exam_label?: string | null
          exam_year?: number | null
          file_kind?: string
          id?: string
          is_anon?: boolean
          kind?: string
          pages?: number
          preview?: Json
          rights_confirmed?: boolean
          saves?: number
          seed?: boolean
          sem?: number | null
          status?: string
          subject_id?: string
          title?: string
          unit?: number | null
          upvotes?: number
          views?: number
        }
        Relationships: [
          {
            foreignKeyName: "notes_author_id_fkey"
            columns: ["author_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notes_campus_id_fkey"
            columns: ["campus_id"]
            isOneToOne: false
            referencedRelation: "campuses"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notes_subject_id_fkey"
            columns: ["subject_id"]
            isOneToOne: false
            referencedRelation: "subjects"
            referencedColumns: ["id"]
          },
        ]
      }
      notice_dismissals: {
        Row: {
          notice_id: string
          user_id: string
        }
        Insert: {
          notice_id: string
          user_id: string
        }
        Update: {
          notice_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "notice_dismissals_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      notice_reads: {
        Row: {
          notice_id: string
          read_at: string
          user_id: string
        }
        Insert: {
          notice_id: string
          read_at?: string
          user_id: string
        }
        Update: {
          notice_id?: string
          read_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "notice_reads_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      official_notices: {
        Row: {
          body: string
          campus_id: string
          created_at: string
          expires_at: string | null
          from_name: string
          id: string
          seed: boolean
          title: string
          urgent: boolean
        }
        Insert: {
          body?: string
          campus_id: string
          created_at?: string
          expires_at?: string | null
          from_name?: string
          id?: string
          seed?: boolean
          title: string
          urgent?: boolean
        }
        Update: {
          body?: string
          campus_id?: string
          created_at?: string
          expires_at?: string | null
          from_name?: string
          id?: string
          seed?: boolean
          title?: string
          urgent?: boolean
        }
        Relationships: [
          {
            foreignKeyName: "official_notices_campus_id_fkey"
            columns: ["campus_id"]
            isOneToOne: false
            referencedRelation: "campuses"
            referencedColumns: ["id"]
          },
        ]
      }
      payout_methods: {
        Row: {
          consent_at: string | null
          pan_masked: string | null
          pan_name_verified_at: string | null
          penny_ref: string | null
          penny_sends: number
          penny_window_started: string | null
          updated_at: string
          upi_id: string | null
          upi_verified_at: string | null
          user_id: string
        }
        Insert: {
          consent_at?: string | null
          pan_masked?: string | null
          pan_name_verified_at?: string | null
          penny_ref?: string | null
          penny_sends?: number
          penny_window_started?: string | null
          updated_at?: string
          upi_id?: string | null
          upi_verified_at?: string | null
          user_id: string
        }
        Update: {
          consent_at?: string | null
          pan_masked?: string | null
          pan_name_verified_at?: string | null
          penny_ref?: string | null
          penny_sends?: number
          penny_window_started?: string | null
          updated_at?: string
          upi_id?: string | null
          upi_verified_at?: string | null
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "payout_methods_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: true
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      poll_options: {
        Row: {
          id: string
          label: string
          position: number
          post_id: string | null
          story_id: string | null
        }
        Insert: {
          id?: string
          label: string
          position: number
          post_id?: string | null
          story_id?: string | null
        }
        Update: {
          id?: string
          label?: string
          position?: number
          post_id?: string | null
          story_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "poll_options_post_id_fkey"
            columns: ["post_id"]
            isOneToOne: false
            referencedRelation: "posts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "poll_options_story_id_fkey"
            columns: ["story_id"]
            isOneToOne: false
            referencedRelation: "stories"
            referencedColumns: ["id"]
          },
        ]
      }
      poll_votes: {
        Row: {
          created_at: string
          option_id: string
          post_id: string | null
          story_id: string | null
          user_id: string
        }
        Insert: {
          created_at?: string
          option_id: string
          post_id?: string | null
          story_id?: string | null
          user_id: string
        }
        Update: {
          created_at?: string
          option_id?: string
          post_id?: string | null
          story_id?: string | null
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "poll_votes_option_id_fkey"
            columns: ["option_id"]
            isOneToOne: false
            referencedRelation: "poll_options"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "poll_votes_post_id_fkey"
            columns: ["post_id"]
            isOneToOne: false
            referencedRelation: "posts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "poll_votes_story_id_fkey"
            columns: ["story_id"]
            isOneToOne: false
            referencedRelation: "stories"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "poll_votes_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      portfolio_settings: {
        Row: {
          public_link: boolean
          user_id: string
        }
        Insert: {
          public_link?: boolean
          user_id: string
        }
        Update: {
          public_link?: boolean
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "portfolio_settings_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: true
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      post_media: {
        Row: {
          alt: string
          blurred: boolean | null
          duration_sec: number | null
          filter: string | null
          id: string
          kind: string
          path: string | null
          position: number
          post_id: string
          ratio: number
          seed: boolean
          size_bytes: number | null
          tint: string | null
        }
        Insert: {
          alt?: string
          blurred?: boolean | null
          duration_sec?: number | null
          filter?: string | null
          id?: string
          kind: string
          path?: string | null
          position: number
          post_id: string
          ratio: number
          seed?: boolean
          size_bytes?: number | null
          tint?: string | null
        }
        Update: {
          alt?: string
          blurred?: boolean | null
          duration_sec?: number | null
          filter?: string | null
          id?: string
          kind?: string
          path?: string | null
          position?: number
          post_id?: string
          ratio?: number
          seed?: boolean
          size_bytes?: number | null
          tint?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "post_media_post_id_fkey"
            columns: ["post_id"]
            isOneToOne: false
            referencedRelation: "posts"
            referencedColumns: ["id"]
          },
        ]
      }
      post_votes: {
        Row: {
          post_id: string
          user_id: string
          value: number
        }
        Insert: {
          post_id: string
          user_id: string
          value: number
        }
        Update: {
          post_id?: string
          user_id?: string
          value?: number
        }
        Relationships: [
          {
            foreignKeyName: "post_votes_post_id_fkey"
            columns: ["post_id"]
            isOneToOne: false
            referencedRelation: "posts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "post_votes_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      posts: {
        Row: {
          author_campus_id: string
          author_id: string
          badge: string | null
          body: string
          campus_id: string | null
          college_name: string | null
          community_id: string | null
          created_at: string
          event_id: string | null
          hold_rule: string | null
          id: string
          in_feed: boolean
          is_anon: boolean
          kind: string
          poll_ends_at: string | null
          score: number
          seed: boolean
          status: string
          topic: string
          under_review: boolean
        }
        Insert: {
          author_campus_id: string
          author_id: string
          badge?: string | null
          body?: string
          campus_id?: string | null
          college_name?: string | null
          community_id?: string | null
          created_at?: string
          event_id?: string | null
          hold_rule?: string | null
          id?: string
          in_feed?: boolean
          is_anon?: boolean
          kind: string
          poll_ends_at?: string | null
          score?: number
          seed?: boolean
          status?: string
          topic: string
          under_review?: boolean
        }
        Update: {
          author_campus_id?: string
          author_id?: string
          badge?: string | null
          body?: string
          campus_id?: string | null
          college_name?: string | null
          community_id?: string | null
          created_at?: string
          event_id?: string | null
          hold_rule?: string | null
          id?: string
          in_feed?: boolean
          is_anon?: boolean
          kind?: string
          poll_ends_at?: string | null
          score?: number
          seed?: boolean
          status?: string
          topic?: string
          under_review?: boolean
        }
        Relationships: [
          {
            foreignKeyName: "posts_author_campus_id_fkey"
            columns: ["author_campus_id"]
            isOneToOne: false
            referencedRelation: "campuses"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "posts_author_id_fkey"
            columns: ["author_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "posts_campus_id_fkey"
            columns: ["campus_id"]
            isOneToOne: false
            referencedRelation: "campuses"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "posts_community_id_fkey"
            columns: ["community_id"]
            isOneToOne: false
            referencedRelation: "communities"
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
      proofs: {
        Row: {
          application_id: string
          files: Json
          note: string
          updated_at: string
        }
        Insert: {
          application_id: string
          files?: Json
          note?: string
          updated_at?: string
        }
        Update: {
          application_id?: string
          files?: Json
          note?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "proofs_application_id_fkey"
            columns: ["application_id"]
            isOneToOne: true
            referencedRelation: "applications"
            referencedColumns: ["id"]
          },
        ]
      }
      quest_entries: {
        Row: {
          approved_at: string | null
          club_id: string
          created_at: string
          enrolled_by: string | null
          progress: number
          quest_id: string
          submitted_at: string | null
        }
        Insert: {
          approved_at?: string | null
          club_id: string
          created_at?: string
          enrolled_by?: string | null
          progress?: number
          quest_id: string
          submitted_at?: string | null
        }
        Update: {
          approved_at?: string | null
          club_id?: string
          created_at?: string
          enrolled_by?: string | null
          progress?: number
          quest_id?: string
          submitted_at?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "quest_entries_club_id_fkey"
            columns: ["club_id"]
            isOneToOne: false
            referencedRelation: "clubs"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "quest_entries_enrolled_by_fkey"
            columns: ["enrolled_by"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "quest_entries_quest_id_fkey"
            columns: ["quest_id"]
            isOneToOne: false
            referencedRelation: "quests"
            referencedColumns: ["id"]
          },
        ]
      }
      quests: {
        Row: {
          campus_id: string | null
          created_at: string
          ends_at: string
          id: string
          rule: string
          scope: string
          seed: boolean
          target: number | null
          title: string
          xp: number
        }
        Insert: {
          campus_id?: string | null
          created_at?: string
          ends_at: string
          id?: string
          rule: string
          scope: string
          seed?: boolean
          target?: number | null
          title: string
          xp: number
        }
        Update: {
          campus_id?: string | null
          created_at?: string
          ends_at?: string
          id?: string
          rule?: string
          scope?: string
          seed?: boolean
          target?: number | null
          title?: string
          xp?: number
        }
        Relationships: [
          {
            foreignKeyName: "quests_campus_id_fkey"
            columns: ["campus_id"]
            isOneToOne: false
            referencedRelation: "campuses"
            referencedColumns: ["id"]
          },
        ]
      }
      reports: {
        Row: {
          campus_id: string | null
          case_id: string | null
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
          case_id?: string | null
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
          case_id?: string | null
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
            foreignKeyName: "reports_case_id_fkey"
            columns: ["case_id"]
            isOneToOne: false
            referencedRelation: "mod_cases"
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
      reviews: {
        Row: {
          action: string
          application_id: string
          created_at: string
          id: string
          note: string | null
          reviewer_id: string | null
        }
        Insert: {
          action: string
          application_id: string
          created_at?: string
          id?: string
          note?: string | null
          reviewer_id?: string | null
        }
        Update: {
          action?: string
          application_id?: string
          created_at?: string
          id?: string
          note?: string | null
          reviewer_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "reviews_application_id_fkey"
            columns: ["application_id"]
            isOneToOne: false
            referencedRelation: "applications"
            referencedColumns: ["id"]
          },
        ]
      }
      saved_gigs: {
        Row: {
          created_at: string
          gig_id: string
          user_id: string
        }
        Insert: {
          created_at?: string
          gig_id: string
          user_id: string
        }
        Update: {
          created_at?: string
          gig_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "saved_gigs_gig_id_fkey"
            columns: ["gig_id"]
            isOneToOne: false
            referencedRelation: "gigs"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "saved_gigs_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      saves: {
        Row: {
          created_at: string
          post_id: string
          user_id: string
        }
        Insert: {
          created_at?: string
          post_id: string
          user_id: string
        }
        Update: {
          created_at?: string
          post_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "saves_post_id_fkey"
            columns: ["post_id"]
            isOneToOne: false
            referencedRelation: "posts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "saves_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      seat_holds: {
        Row: {
          event_id: string
          expires_at: string
          user_id: string
        }
        Insert: {
          event_id: string
          expires_at: string
          user_id: string
        }
        Update: {
          event_id?: string
          expires_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "seat_holds_event_id_fkey"
            columns: ["event_id"]
            isOneToOne: false
            referencedRelation: "events"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "seat_holds_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      spark_actions: {
        Row: {
          created_at: string
          kind: string
          target_id: string
          user_id: string
        }
        Insert: {
          created_at?: string
          kind: string
          target_id: string
          user_id: string
        }
        Update: {
          created_at?: string
          kind?: string
          target_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "spark_actions_target_id_fkey"
            columns: ["target_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "spark_actions_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      spark_invites: {
        Row: {
          expires_at: string
          from_id: string
          id: string
          message: string | null
          plan: string
          replied_at: string | null
          reply_kind: string | null
          seed: boolean
          sent_at: string
          spot_id: string | null
          spot_name: string
          suggested_time: string | null
          to_id: string
          when_text: string
        }
        Insert: {
          expires_at?: string
          from_id: string
          id?: string
          message?: string | null
          plan: string
          replied_at?: string | null
          reply_kind?: string | null
          seed?: boolean
          sent_at?: string
          spot_id?: string | null
          spot_name: string
          suggested_time?: string | null
          to_id: string
          when_text: string
        }
        Update: {
          expires_at?: string
          from_id?: string
          id?: string
          message?: string | null
          plan?: string
          replied_at?: string | null
          reply_kind?: string | null
          seed?: boolean
          sent_at?: string
          spot_id?: string | null
          spot_name?: string
          suggested_time?: string | null
          to_id?: string
          when_text?: string
        }
        Relationships: [
          {
            foreignKeyName: "spark_invites_from_id_fkey"
            columns: ["from_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "spark_invites_spot_id_fkey"
            columns: ["spot_id"]
            isOneToOne: false
            referencedRelation: "spots"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "spark_invites_to_id_fkey"
            columns: ["to_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      spark_prefs: {
        Row: {
          discover_on: boolean
          intents: string[]
          looking_for: string
          paused_until: string | null
          priority: string
          scope: string
          seed: boolean
          updated_at: string
          user_id: string
          year_pref: string
        }
        Insert: {
          discover_on?: boolean
          intents?: string[]
          looking_for?: string
          paused_until?: string | null
          priority?: string
          scope?: string
          seed?: boolean
          updated_at?: string
          user_id: string
          year_pref?: string
        }
        Update: {
          discover_on?: boolean
          intents?: string[]
          looking_for?: string
          paused_until?: string | null
          priority?: string
          scope?: string
          seed?: boolean
          updated_at?: string
          user_id?: string
          year_pref?: string
        }
        Relationships: [
          {
            foreignKeyName: "spark_prefs_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: true
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      spot_saves: {
        Row: {
          created_at: string
          spot_id: string
          user_id: string
        }
        Insert: {
          created_at?: string
          spot_id: string
          user_id: string
        }
        Update: {
          created_at?: string
          spot_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "spot_saves_spot_id_fkey"
            columns: ["spot_id"]
            isOneToOne: false
            referencedRelation: "spots"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "spot_saves_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      spot_tag_votes: {
        Row: {
          created_at: string
          label: string
          spot_id: string
          user_id: string
        }
        Insert: {
          created_at?: string
          label: string
          spot_id: string
          user_id: string
        }
        Update: {
          created_at?: string
          label?: string
          spot_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "spot_tag_votes_spot_id_label_fkey"
            columns: ["spot_id", "label"]
            isOneToOne: false
            referencedRelation: "spot_tags"
            referencedColumns: ["spot_id", "label"]
          },
          {
            foreignKeyName: "spot_tag_votes_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      spot_tags: {
        Row: {
          label: string
          position: number
          spot_id: string
        }
        Insert: {
          label: string
          position?: number
          spot_id: string
        }
        Update: {
          label?: string
          position?: number
          spot_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "spot_tags_spot_id_fkey"
            columns: ["spot_id"]
            isOneToOne: false
            referencedRelation: "spots"
            referencedColumns: ["id"]
          },
        ]
      }
      spots: {
        Row: {
          active: boolean
          busy_label: string
          busy_note: string
          campus_id: string
          cat_label: string
          category: string
          created_at: string
          deal_title: string | null
          hours: string
          id: string
          lat: number
          lng: number
          name: string
          on_campus: boolean
          price_band: string | null
          seed: boolean
          slug: string
          tint: string
        }
        Insert: {
          active?: boolean
          busy_label?: string
          busy_note?: string
          campus_id: string
          cat_label: string
          category: string
          created_at?: string
          deal_title?: string | null
          hours?: string
          id?: string
          lat: number
          lng: number
          name: string
          on_campus?: boolean
          price_band?: string | null
          seed?: boolean
          slug: string
          tint?: string
        }
        Update: {
          active?: boolean
          busy_label?: string
          busy_note?: string
          campus_id?: string
          cat_label?: string
          category?: string
          created_at?: string
          deal_title?: string | null
          hours?: string
          id?: string
          lat?: number
          lng?: number
          name?: string
          on_campus?: boolean
          price_band?: string | null
          seed?: boolean
          slug?: string
          tint?: string
        }
        Relationships: [
          {
            foreignKeyName: "spots_campus_id_fkey"
            columns: ["campus_id"]
            isOneToOne: false
            referencedRelation: "campuses"
            referencedColumns: ["id"]
          },
        ]
      }
      squad_invites: {
        Row: {
          created_by: string
          expires_at: string
          squad_id: string
          token: string
        }
        Insert: {
          created_by: string
          expires_at?: string
          squad_id: string
          token: string
        }
        Update: {
          created_by?: string
          expires_at?: string
          squad_id?: string
          token?: string
        }
        Relationships: [
          {
            foreignKeyName: "squad_invites_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "squad_invites_squad_id_fkey"
            columns: ["squad_id"]
            isOneToOne: false
            referencedRelation: "squads"
            referencedColumns: ["id"]
          },
        ]
      }
      squad_members: {
        Row: {
          joined_at: string
          last_read_at: string | null
          muted: boolean
          squad_id: string
          user_id: string
        }
        Insert: {
          joined_at?: string
          last_read_at?: string | null
          muted?: boolean
          squad_id: string
          user_id: string
        }
        Update: {
          joined_at?: string
          last_read_at?: string | null
          muted?: boolean
          squad_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "squad_members_squad_id_fkey"
            columns: ["squad_id"]
            isOneToOne: false
            referencedRelation: "squads"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "squad_members_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      squad_messages: {
        Row: {
          body: string
          created_at: string
          id: string
          seed: boolean
          sender_id: string | null
          squad_id: string
          system: boolean
        }
        Insert: {
          body: string
          created_at?: string
          id?: string
          seed?: boolean
          sender_id?: string | null
          squad_id: string
          system?: boolean
        }
        Update: {
          body?: string
          created_at?: string
          id?: string
          seed?: boolean
          sender_id?: string | null
          squad_id?: string
          system?: boolean
        }
        Relationships: [
          {
            foreignKeyName: "squad_messages_sender_id_fkey"
            columns: ["sender_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "squad_messages_squad_id_fkey"
            columns: ["squad_id"]
            isOneToOne: false
            referencedRelation: "squads"
            referencedColumns: ["id"]
          },
        ]
      }
      squad_poll_options: {
        Row: {
          id: string
          label: string
          poll_id: string
          position: number
        }
        Insert: {
          id?: string
          label: string
          poll_id: string
          position: number
        }
        Update: {
          id?: string
          label?: string
          poll_id?: string
          position?: number
        }
        Relationships: [
          {
            foreignKeyName: "squad_poll_options_poll_id_fkey"
            columns: ["poll_id"]
            isOneToOne: false
            referencedRelation: "squad_polls"
            referencedColumns: ["id"]
          },
        ]
      }
      squad_poll_votes: {
        Row: {
          option_id: string
          poll_id: string
          user_id: string
        }
        Insert: {
          option_id: string
          poll_id: string
          user_id: string
        }
        Update: {
          option_id?: string
          poll_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "squad_poll_votes_poll_id_fkey"
            columns: ["poll_id"]
            isOneToOne: false
            referencedRelation: "squad_polls"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "squad_poll_votes_poll_id_option_id_fkey"
            columns: ["poll_id", "option_id"]
            isOneToOne: false
            referencedRelation: "squad_poll_options"
            referencedColumns: ["poll_id", "id"]
          },
          {
            foreignKeyName: "squad_poll_votes_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      squad_polls: {
        Row: {
          created_at: string
          created_by: string | null
          id: string
          question: string
          squad_id: string
        }
        Insert: {
          created_at?: string
          created_by?: string | null
          id?: string
          question: string
          squad_id: string
        }
        Update: {
          created_at?: string
          created_by?: string | null
          id?: string
          question?: string
          squad_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "squad_polls_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "squad_polls_squad_id_fkey"
            columns: ["squad_id"]
            isOneToOne: false
            referencedRelation: "squads"
            referencedColumns: ["id"]
          },
        ]
      }
      squads: {
        Row: {
          campus_id: string
          created_at: string
          created_by: string | null
          event_at: string | null
          event_id: string | null
          event_title: string | null
          id: string
          max_members: number
          name: string
          seed: boolean
        }
        Insert: {
          campus_id: string
          created_at?: string
          created_by?: string | null
          event_at?: string | null
          event_id?: string | null
          event_title?: string | null
          id?: string
          max_members?: number
          name: string
          seed?: boolean
        }
        Update: {
          campus_id?: string
          created_at?: string
          created_by?: string | null
          event_at?: string | null
          event_id?: string | null
          event_title?: string | null
          id?: string
          max_members?: number
          name?: string
          seed?: boolean
        }
        Relationships: [
          {
            foreignKeyName: "squads_campus_id_fkey"
            columns: ["campus_id"]
            isOneToOne: false
            referencedRelation: "campuses"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "squads_created_by_fkey"
            columns: ["created_by"]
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
      stories: {
        Row: {
          audience: string
          author_id: string
          campus_id: string
          caption: string | null
          created_at: string
          expires_at: string
          id: string
          media_id: string
          poll_question: string | null
          post_id: string
          removed: boolean
          seed: boolean
          under_review: boolean
        }
        Insert: {
          audience?: string
          author_id: string
          campus_id: string
          caption?: string | null
          created_at?: string
          expires_at?: string
          id?: string
          media_id: string
          poll_question?: string | null
          post_id: string
          removed?: boolean
          seed?: boolean
          under_review?: boolean
        }
        Update: {
          audience?: string
          author_id?: string
          campus_id?: string
          caption?: string | null
          created_at?: string
          expires_at?: string
          id?: string
          media_id?: string
          poll_question?: string | null
          post_id?: string
          removed?: boolean
          seed?: boolean
          under_review?: boolean
        }
        Relationships: [
          {
            foreignKeyName: "stories_author_id_fkey"
            columns: ["author_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "stories_campus_id_fkey"
            columns: ["campus_id"]
            isOneToOne: false
            referencedRelation: "campuses"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "stories_media_id_fkey"
            columns: ["media_id"]
            isOneToOne: false
            referencedRelation: "post_media"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "stories_post_id_fkey"
            columns: ["post_id"]
            isOneToOne: false
            referencedRelation: "posts"
            referencedColumns: ["id"]
          },
        ]
      }
      story_replies: {
        Row: {
          body: string
          created_at: string
          id: string
          sender_id: string
          story_id: string
        }
        Insert: {
          body: string
          created_at?: string
          id?: string
          sender_id: string
          story_id: string
        }
        Update: {
          body?: string
          created_at?: string
          id?: string
          sender_id?: string
          story_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "story_replies_sender_id_fkey"
            columns: ["sender_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "story_replies_story_id_fkey"
            columns: ["story_id"]
            isOneToOne: false
            referencedRelation: "stories"
            referencedColumns: ["id"]
          },
        ]
      }
      story_seen: {
        Row: {
          author_id: string
          seen_at: string
          user_id: string
        }
        Insert: {
          author_id: string
          seen_at?: string
          user_id: string
        }
        Update: {
          author_id?: string
          seen_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "story_seen_author_id_fkey"
            columns: ["author_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "story_seen_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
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
      subjects: {
        Row: {
          branch: string
          campus_id: string
          code: string
          created_at: string
          id: string
          name: string
          seed: boolean
          sem: number
          short: string
          tint: string
        }
        Insert: {
          branch: string
          campus_id: string
          code: string
          created_at?: string
          id?: string
          name: string
          seed?: boolean
          sem: number
          short: string
          tint?: string
        }
        Update: {
          branch?: string
          campus_id?: string
          code?: string
          created_at?: string
          id?: string
          name?: string
          seed?: boolean
          sem?: number
          short?: string
          tint?: string
        }
        Relationships: [
          {
            foreignKeyName: "subjects_campus_id_fkey"
            columns: ["campus_id"]
            isOneToOne: false
            referencedRelation: "campuses"
            referencedColumns: ["id"]
          },
        ]
      }
      tds_entries: {
        Row: {
          certificate_issued_at: string | null
          created_at: string
          earning_id: string
          fy: string
          gross_paise: number
          id: string
          student_id: string
          tds_paise: number
        }
        Insert: {
          certificate_issued_at?: string | null
          created_at?: string
          earning_id: string
          fy: string
          gross_paise: number
          id?: string
          student_id: string
          tds_paise: number
        }
        Update: {
          certificate_issued_at?: string | null
          created_at?: string
          earning_id?: string
          fy?: string
          gross_paise?: number
          id?: string
          student_id?: string
          tds_paise?: number
        }
        Relationships: [
          {
            foreignKeyName: "tds_entries_earning_id_fkey"
            columns: ["earning_id"]
            isOneToOne: false
            referencedRelation: "earnings"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "tds_entries_student_id_fkey"
            columns: ["student_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      tea_uploads: {
        Row: {
          created_at: string
          path: string
          used_at: string | null
          user_id: string
        }
        Insert: {
          created_at?: string
          path: string
          used_at?: string | null
          user_id: string
        }
        Update: {
          created_at?: string
          path?: string
          used_at?: string | null
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "tea_uploads_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      team_members: {
        Row: {
          event_id: string
          invited_at: string
          status: string
          team_id: string
          user_id: string
        }
        Insert: {
          event_id: string
          invited_at?: string
          status: string
          team_id: string
          user_id: string
        }
        Update: {
          event_id?: string
          invited_at?: string
          status?: string
          team_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "team_members_event_id_fkey"
            columns: ["event_id"]
            isOneToOne: false
            referencedRelation: "events"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "team_members_team_id_fkey"
            columns: ["team_id"]
            isOneToOne: false
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "team_members_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      teams: {
        Row: {
          captain_id: string
          code: string
          created_at: string
          event_id: string
          id: string
          name: string
          registered_at: string | null
        }
        Insert: {
          captain_id: string
          code: string
          created_at?: string
          event_id: string
          id?: string
          name: string
          registered_at?: string | null
        }
        Update: {
          captain_id?: string
          code?: string
          created_at?: string
          event_id?: string
          id?: string
          name?: string
          registered_at?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "teams_captain_id_fkey"
            columns: ["captain_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "teams_event_id_fkey"
            columns: ["event_id"]
            isOneToOne: false
            referencedRelation: "events"
            referencedColumns: ["id"]
          },
        ]
      }
      ticket_payments: {
        Row: {
          created_at: string
          event_id: string
          gst_paise: number
          id: string
          method: string
          paid_at: string | null
          platform_fee_paise: number
          provider: string
          provider_ref: string | null
          refund_paise: number | null
          refund_ref: string | null
          refunded_at: string | null
          status: string
          subtotal_paise: number
          ticket_id: string | null
          total_paise: number
          user_id: string | null
        }
        Insert: {
          created_at?: string
          event_id: string
          gst_paise: number
          id?: string
          method: string
          paid_at?: string | null
          platform_fee_paise: number
          provider?: string
          provider_ref?: string | null
          refund_paise?: number | null
          refund_ref?: string | null
          refunded_at?: string | null
          status?: string
          subtotal_paise: number
          ticket_id?: string | null
          total_paise: number
          user_id?: string | null
        }
        Update: {
          created_at?: string
          event_id?: string
          gst_paise?: number
          id?: string
          method?: string
          paid_at?: string | null
          platform_fee_paise?: number
          provider?: string
          provider_ref?: string | null
          refund_paise?: number | null
          refund_ref?: string | null
          refunded_at?: string | null
          status?: string
          subtotal_paise?: number
          ticket_id?: string | null
          total_paise?: number
          user_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "ticket_payments_event_id_fkey"
            columns: ["event_id"]
            isOneToOne: false
            referencedRelation: "events"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "ticket_payments_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      tickets: {
        Row: {
          checked_in_at: string | null
          event_id: string
          id: string
          issued_at: string
          paid_paise: number | null
          status: string
          team_id: string | null
          user_id: string
        }
        Insert: {
          checked_in_at?: string | null
          event_id: string
          id?: string
          issued_at?: string
          paid_paise?: number | null
          status?: string
          team_id?: string | null
          user_id: string
        }
        Update: {
          checked_in_at?: string | null
          event_id?: string
          id?: string
          issued_at?: string
          paid_paise?: number | null
          status?: string
          team_id?: string | null
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "tickets_event_id_fkey"
            columns: ["event_id"]
            isOneToOne: false
            referencedRelation: "events"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "tickets_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      timetable_adoptions: {
        Row: {
          reminders_on: boolean
          timetable_id: string
          user_id: string
        }
        Insert: {
          reminders_on?: boolean
          timetable_id: string
          user_id: string
        }
        Update: {
          reminders_on?: boolean
          timetable_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "timetable_adoptions_timetable_id_fkey"
            columns: ["timetable_id"]
            isOneToOne: false
            referencedRelation: "timetables"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "timetable_adoptions_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: true
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      timetable_classes: {
        Row: {
          day: number
          ends: string
          id: string
          is_lab: boolean
          position: number
          room: string
          starts: string
          subject: string
          subject_id: string | null
          timetable_id: string
        }
        Insert: {
          day: number
          ends: string
          id?: string
          is_lab?: boolean
          position: number
          room?: string
          starts: string
          subject: string
          subject_id?: string | null
          timetable_id: string
        }
        Update: {
          day?: number
          ends?: string
          id?: string
          is_lab?: boolean
          position?: number
          room?: string
          starts?: string
          subject?: string
          subject_id?: string | null
          timetable_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "timetable_classes_subject_id_fkey"
            columns: ["subject_id"]
            isOneToOne: false
            referencedRelation: "subjects"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "timetable_classes_timetable_id_fkey"
            columns: ["timetable_id"]
            isOneToOne: false
            referencedRelation: "timetables"
            referencedColumns: ["id"]
          },
        ]
      }
      timetables: {
        Row: {
          branch: string
          campus_id: string
          created_at: string
          id: string
          made_by: string | null
          made_by_label: string
          name: string
          seed: boolean
        }
        Insert: {
          branch: string
          campus_id: string
          created_at?: string
          id?: string
          made_by?: string | null
          made_by_label: string
          name: string
          seed?: boolean
        }
        Update: {
          branch?: string
          campus_id?: string
          created_at?: string
          id?: string
          made_by?: string | null
          made_by_label?: string
          name?: string
          seed?: boolean
        }
        Relationships: [
          {
            foreignKeyName: "timetables_campus_id_fkey"
            columns: ["campus_id"]
            isOneToOne: false
            referencedRelation: "campuses"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "timetables_made_by_fkey"
            columns: ["made_by"]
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
      user_settings: {
        Row: {
          deletion_at: string | null
          dms: boolean
          events: boolean
          notices: boolean
          quiet_end: string
          quiet_hours: boolean
          quiet_start: string
          replies: boolean
          user_id: string
        }
        Insert: {
          deletion_at?: string | null
          dms?: boolean
          events?: boolean
          notices?: boolean
          quiet_end?: string
          quiet_hours?: boolean
          quiet_start?: string
          replies?: boolean
          user_id: string
        }
        Update: {
          deletion_at?: string | null
          dms?: boolean
          events?: boolean
          notices?: boolean
          quiet_end?: string
          quiet_hours?: boolean
          quiet_start?: string
          replies?: boolean
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "user_settings_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: true
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      user_subjects: {
        Row: {
          mine: boolean
          subject_id: string
          user_id: string
        }
        Insert: {
          mine: boolean
          subject_id: string
          user_id: string
        }
        Update: {
          mine?: boolean
          subject_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "user_subjects_subject_id_fkey"
            columns: ["subject_id"]
            isOneToOne: false
            referencedRelation: "subjects"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "user_subjects_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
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
          karma_debt: number
          onboarding: string
          verified_status: string
        }
        Insert: {
          campus_id?: string | null
          created_at?: string
          follow_notices?: boolean
          id: string
          karma?: number
          karma_debt?: number
          onboarding?: string
          verified_status?: string
        }
        Update: {
          campus_id?: string | null
          created_at?: string
          follow_notices?: boolean
          id?: string
          karma?: number
          karma_debt?: number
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
      withdrawal_allocations: {
        Row: {
          earning_id: string
          paise: number
          withdrawal_id: string
        }
        Insert: {
          earning_id: string
          paise: number
          withdrawal_id: string
        }
        Update: {
          earning_id?: string
          paise?: number
          withdrawal_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "withdrawal_allocations_earning_id_fkey"
            columns: ["earning_id"]
            isOneToOne: false
            referencedRelation: "earnings"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "withdrawal_allocations_withdrawal_id_fkey"
            columns: ["withdrawal_id"]
            isOneToOne: false
            referencedRelation: "withdrawals"
            referencedColumns: ["id"]
          },
        ]
      }
      withdrawals: {
        Row: {
          amount_paise: number
          created_at: string
          expected_at: string
          fee_paise: number
          id: string
          idempotency_key: string
          note: string | null
          provider_ref: string | null
          receive_paise: number
          ref: string
          sent_at: string | null
          settled_at: string | null
          speed: string
          status: string
          student_id: string
          upi_id: string
        }
        Insert: {
          amount_paise: number
          created_at?: string
          expected_at: string
          fee_paise: number
          id?: string
          idempotency_key: string
          note?: string | null
          provider_ref?: string | null
          receive_paise: number
          ref: string
          sent_at?: string | null
          settled_at?: string | null
          speed: string
          status?: string
          student_id: string
          upi_id: string
        }
        Update: {
          amount_paise?: number
          created_at?: string
          expected_at?: string
          fee_paise?: number
          id?: string
          idempotency_key?: string
          note?: string | null
          provider_ref?: string | null
          receive_paise?: number
          ref?: string
          sent_at?: string | null
          settled_at?: string | null
          speed?: string
          status?: string
          student_id?: string
          upi_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "withdrawals_student_id_fkey"
            columns: ["student_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      work_milestones: {
        Row: {
          application_id: string
          done: boolean
          idx: number
          label: string
        }
        Insert: {
          application_id: string
          done?: boolean
          idx: number
          label: string
        }
        Update: {
          application_id?: string
          done?: boolean
          idx?: number
          label?: string
        }
        Relationships: [
          {
            foreignKeyName: "work_milestones_application_id_fkey"
            columns: ["application_id"]
            isOneToOne: false
            referencedRelation: "applications"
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
      create_meetup: {
        Args: {
          p_description?: string
          p_duration_hours: number
          p_exact_spot?: string
          p_max: number
          p_spot: string
          p_starts_at: string
          p_title: string
          p_visibility: string
        }
        Returns: string
      }
      create_squad: {
        Args: {
          p_event_at?: string
          p_event_id?: string
          p_event_title?: string
          p_name: string
        }
        Returns: string
      }
      create_squad_poll: {
        Args: { p_options: string[]; p_question: string; p_squad: string }
        Returns: string
      }
      crew_admin_create_channel: {
        Args: { p_admin_only: boolean; p_club: string; p_name: string }
        Returns: Json
      }
      crew_admin_create_task: {
        Args: {
          p_assignee: string
          p_club: string
          p_deliverables: string[]
          p_due: string
          p_pay_paise?: number
          p_reward: string
          p_title: string
          p_xp?: number
        }
        Returns: Json
      }
      crew_admin_decide_approval: {
        Args: { p_approve: boolean; p_club: string; p_user: string }
        Returns: undefined
      }
      crew_admin_list_approvals: { Args: { p_club: string }; Returns: Json }
      crew_admin_list_members: { Args: { p_club: string }; Returns: Json }
      crew_admin_list_tasks: { Args: { p_club: string }; Returns: Json }
      crew_admin_pin_message: {
        Args: { p_channel: string; p_club: string; p_text: string }
        Returns: undefined
      }
      crew_admin_post: {
        Args: { p_body: string; p_club: string; p_event?: string }
        Returns: Json
      }
      crew_admin_remove_member: {
        Args: { p_club: string; p_user: string }
        Returns: undefined
      }
      crew_admin_review_task: {
        Args: { p_decision: string; p_note?: string; p_task: string }
        Returns: Json
      }
      crew_admin_set_member_role: {
        Args: { p_club: string; p_role: string; p_user: string }
        Returns: undefined
      }
      crew_advance_task: {
        Args: { p_action: string; p_attachment?: string; p_task: string }
        Returns: Json
      }
      crew_ask_task_question: {
        Args: { p_task: string; p_text: string }
        Returns: undefined
      }
      crew_clout_board: { Args: { p_scope: string }; Returns: Json }
      crew_decide_quest: {
        Args: { p_approve: boolean; p_club: string; p_quest: string }
        Returns: undefined
      }
      crew_enroll_quest: { Args: { p_quest: string }; Returns: boolean }
      crew_get_channel: {
        Args: { p_channel: string; p_club: string }
        Returns: Json
      }
      crew_get_club: { Args: { p_club: string }; Returns: Json }
      crew_get_task: { Args: { p_task: string }; Returns: Json }
      crew_join_club: { Args: { p_club: string }; Returns: string }
      crew_list_channels: { Args: { p_club: string }; Returns: Json }
      crew_list_clubs: { Args: { p_filter?: string }; Returns: Json }
      crew_list_events: { Args: { p_club: string }; Returns: Json }
      crew_list_members: { Args: { p_club: string }; Returns: Json }
      crew_list_posts: { Args: { p_club: string }; Returns: Json }
      crew_list_quests: { Args: never; Returns: Json }
      crew_list_tasks: { Args: { p_filter?: string }; Returns: Json }
      crew_send_channel_message: {
        Args: { p_channel: string; p_club: string; p_text: string }
        Returns: Json
      }
      crew_set_channel_muted: {
        Args: { p_club: string; p_muted: boolean }
        Returns: undefined
      }
      crew_set_quest_progress: {
        Args: { p_club: string; p_progress: number; p_quest: string }
        Returns: undefined
      }
      crew_submit_quest: { Args: { p_quest: string }; Returns: boolean }
      decide_meetup_join: {
        Args: { p_approve: boolean; p_id: string; p_user: string }
        Returns: undefined
      }
      dm_accept_request: { Args: { p_request: string }; Returns: string }
      dm_block: { Args: { p_chat: string }; Returns: undefined }
      dm_get_chat: { Args: { p_chat: string }; Returns: Json }
      dm_get_read_receipts: { Args: never; Returns: boolean }
      dm_get_squad: { Args: { p_squad: string }; Returns: Json }
      dm_ignore_request: { Args: { p_request: string }; Returns: undefined }
      dm_leave_squad: { Args: { p_squad: string }; Returns: undefined }
      dm_list_chats: { Args: never; Returns: Json }
      dm_list_requests: { Args: never; Returns: Json }
      dm_open_chat: { Args: { p_user: string }; Returns: string }
      dm_request_quota: { Args: never; Returns: Json }
      dm_search_people: {
        Args: { p_query: string }
        Returns: {
          initials: string
          name: string
          shares_club: boolean
          user_id: string
        }[]
      }
      dm_send_message: {
        Args: { p_chat: string; p_text: string }
        Returns: Json
      }
      dm_send_photo: {
        Args: {
          p_media: string
          p_name: string
          p_post: string
          p_recipient: string
        }
        Returns: Json
      }
      dm_send_squad_message: {
        Args: { p_squad: string; p_text: string }
        Returns: undefined
      }
      dm_set_chat_muted: {
        Args: { p_chat: string; p_muted: boolean }
        Returns: undefined
      }
      dm_set_read_receipts: { Args: { p_on: boolean }; Returns: undefined }
      dm_set_squad_muted: {
        Args: { p_muted: boolean; p_squad: string }
        Returns: undefined
      }
      dm_share_photo: {
        Args: { p_media: string; p_post: string; p_recipient: string }
        Returns: Json
      }
      dm_unread_count: { Args: never; Returns: number }
      dm_vote_squad_poll: {
        Args: { p_option: string; p_poll: string; p_squad: string }
        Returns: undefined
      }
      extend_location_share: { Args: never; Returns: Json }
      hustle_add_dispute_evidence: {
        Args: { p_attachments: string[]; p_statement: string; p_work: string }
        Returns: Json
      }
      hustle_agree_payout_consent: { Args: never; Returns: Json }
      hustle_apply: {
        Args: {
          p_availability: string
          p_gig: string
          p_pitch: string
          p_portfolio: string[]
          p_scope_accepted: boolean
        }
        Returns: Json
      }
      hustle_calculate_take_home: {
        Args: { p_kind: string; p_lifetime_paise: number; p_pay_paise: number }
        Returns: Json
      }
      hustle_confirm_penny_drop: {
        Args: { p_ok: boolean; p_ref: string; p_upi: string; p_user: string }
        Returns: undefined
      }
      hustle_create_listing: {
        Args: {
          p_category: string
          p_condition: string
          p_description: string
          p_negotiable: boolean
          p_photo_count: number
          p_price_paise: number
          p_title: string
        }
        Returns: Json
      }
      hustle_earnings_tick: { Args: never; Returns: number }
      hustle_fee_calc_options: { Args: never; Returns: Json }
      hustle_fund_escrow: {
        Args: { p_gig: string; p_paise: number; p_source?: string }
        Returns: string
      }
      hustle_get_bag: { Args: never; Returns: Json }
      hustle_get_dispute: { Args: { p_work: string }; Returns: Json }
      hustle_get_earning: { Args: { p_earning: string }; Returns: Json }
      hustle_get_gig: { Args: { p_gig: string }; Returns: Json }
      hustle_get_listing: { Args: { p_listing: string }; Returns: Json }
      hustle_get_payout_setup: { Args: never; Returns: Json }
      hustle_get_portfolio: { Args: never; Returns: Json }
      hustle_get_proof: { Args: { p_work: string }; Returns: Json }
      hustle_get_tax_summary: { Args: never; Returns: Json }
      hustle_get_withdraw_options: { Args: never; Returns: Json }
      hustle_get_withdrawal: { Args: { p_withdrawal: string }; Returns: Json }
      hustle_get_workspace: { Args: { p_work: string }; Returns: Json }
      hustle_list_gigs: { Args: { p_filter?: string }; Returns: Json }
      hustle_list_history: { Args: { p_filter?: string }; Returns: Json }
      hustle_list_listings: { Args: { p_category?: string }; Returns: Json }
      hustle_list_work: { Args: { p_tab: string }; Returns: Json }
      hustle_mark_listing_sold: { Args: { p_listing: string }; Returns: Json }
      hustle_mark_pan_name_verified: {
        Args: { p_user: string }
        Returns: undefined
      }
      hustle_mark_tds_certificate_issued: {
        Args: { p_fy: string; p_user: string }
        Returns: undefined
      }
      hustle_open_dispute: { Args: { p_work: string }; Returns: Json }
      hustle_ops_decide_dispute: {
        Args: { p_award_paise: number; p_dispute: string; p_note: string }
        Returns: undefined
      }
      hustle_payout_mark_sent: {
        Args: { p_provider_ref: string; p_withdrawal: string }
        Returns: undefined
      }
      hustle_payout_pan: { Args: { p_user: string }; Returns: string }
      hustle_payout_queue: {
        Args: never
        Returns: {
          created_at: string
          receive_paise: number
          speed: string
          student_id: string
          upi_id: string
          withdrawal_id: string
        }[]
      }
      hustle_payout_set_status: {
        Args: {
          p_note?: string
          p_provider_ref?: string
          p_status: string
          p_withdrawal: string
        }
        Returns: undefined
      }
      hustle_preview_application: { Args: { p_gig: string }; Returns: Json }
      hustle_publisher_applications: { Args: { p_gig: string }; Returns: Json }
      hustle_publisher_review: {
        Args: { p_action: string; p_app: string; p_note?: string }
        Returns: undefined
      }
      hustle_publisher_set_application: {
        Args: { p_app: string; p_status: string }
        Returns: undefined
      }
      hustle_quote_withdrawal: {
        Args: { p_amount_paise: number; p_speed: string }
        Returns: Json
      }
      hustle_reverse_release: {
        Args: { p_earning: string; p_reason: string }
        Returns: undefined
      }
      hustle_save_proof_draft: {
        Args: { p_files: Json; p_note: string; p_work: string }
        Returns: Json
      }
      hustle_set_portfolio_public: { Args: { p_on: boolean }; Returns: Json }
      hustle_start_upi: { Args: { p_upi: string }; Returns: Json }
      hustle_submit_proof: {
        Args: { p_files: Json; p_note: string; p_work: string }
        Returns: Json
      }
      hustle_toggle_milestone: {
        Args: { p_index: number; p_work: string }
        Returns: Json
      }
      hustle_toggle_save_gig: { Args: { p_gig: string }; Returns: boolean }
      hustle_verify_pan: { Args: { p_pan: string }; Returns: Json }
      hustle_withdraw: {
        Args: { p_amount_paise: number; p_key: string; p_speed: string }
        Returns: Json
      }
      hustle_work_counts: { Args: never; Returns: Json }
      id_photos_due_for_purge: {
        Args: never
        Returns: {
          path: string
          verification_id: string
        }[]
      }
      is_username_free: { Args: { p_username: string }; Returns: boolean }
      join_squad: { Args: { p_token: string }; Returns: string }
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
      location_sharing: { Args: never; Returns: Json }
      locations_shared_with_me: { Args: never; Returns: Json }
      mark_id_photo_purged: {
        Args: { p_verification: string }
        Returns: undefined
      }
      meetup_detail: { Args: { p_id: string }; Returns: Json }
      meetup_join_requests: { Args: { p_id: string }; Returns: Json }
      ops_decide_verification: {
        Args: { p_approve: boolean; p_reason?: string; p_verification: string }
        Returns: undefined
      }
      poppin_cancel_rsvp: { Args: { p_event: string }; Returns: Json }
      poppin_confirm_payment: {
        Args: {
          p_amount_paise: number
          p_payment: string
          p_provider_ref: string
          p_user: string
        }
        Returns: Json
      }
      poppin_create_order: {
        Args: { p_event: string; p_method: string }
        Returns: Json
      }
      poppin_create_team: {
        Args: { p_event: string; p_name: string }
        Returns: Json
      }
      poppin_event: { Args: { p_event: string }; Returns: Json }
      poppin_events: {
        Args: { p_category?: string; p_when: string }
        Returns: Json
      }
      poppin_host_attendees: { Args: { p_event: string }; Returns: Json }
      poppin_host_cancel_event: { Args: { p_event: string }; Returns: Json }
      poppin_host_checkin: {
        Args: { p_event: string; p_payload: string }
        Returns: Json
      }
      poppin_host_create_event: { Args: { p_input: Json }; Returns: Json }
      poppin_host_event: { Args: { p_event: string }; Returns: Json }
      poppin_host_events: { Args: never; Returns: Json }
      poppin_host_publish_results: {
        Args: { p_event: string; p_input: Json }
        Returns: Json
      }
      poppin_host_snapshot: { Args: { p_event: string }; Returns: Json }
      poppin_host_sync: {
        Args: { p_event: string; p_records: Json }
        Returns: Json
      }
      poppin_invite: {
        Args: { p_team: string; p_username: string }
        Returns: Json
      }
      poppin_join_team: { Args: { p_code: string }; Returns: Json }
      poppin_lookup_team: { Args: { p_code: string }; Returns: Json }
      poppin_mark_refunded: {
        Args: { p_payment: string; p_refund_ref: string }
        Returns: undefined
      }
      poppin_my_certificates: { Args: never; Returns: Json }
      poppin_my_team: { Args: { p_event: string }; Returns: Json }
      poppin_my_tickets: { Args: never; Returns: Json }
      poppin_process_waitlists: { Args: never; Returns: number }
      poppin_quote: { Args: { p_event: string }; Returns: Json }
      poppin_rate: {
        Args: { p_event: string; p_stars: number }
        Returns: undefined
      }
      poppin_refunds_due: {
        Args: never
        Returns: {
          amount_paise: number
          payment_id: string
          provider_ref: string
        }[]
      }
      poppin_register_team: { Args: { p_team: string }; Returns: Json }
      poppin_results: { Args: { p_event: string }; Returns: Json }
      poppin_rsvp: { Args: { p_event: string }; Returns: Json }
      poppin_ticket: { Args: { p_event: string }; Returns: Json }
      purge_expired_location_shares: { Args: never; Returns: number }
      radar_map: { Args: { p_category?: string }; Returns: Json }
      request_join_meetup: { Args: { p_id: string }; Returns: string }
      request_waitlist: {
        Args: { p_college: string }
        Returns: {
          college: string
          count: number
          target: number
        }[]
      }
      safety_block_user: { Args: { p_user: string }; Returns: undefined }
      safety_blocked_users: { Args: never; Returns: Json }
      safety_is_hidden: {
        Args: { p_id: string; p_kind: string }
        Returns: boolean
      }
      safety_mod_case: { Args: { p_case: string }; Returns: Json }
      safety_mod_queue: { Args: never; Returns: Json }
      safety_mod_status: { Args: never; Returns: Json }
      safety_mod_vote: {
        Args: { p_case: string; p_vote: string }
        Returns: Json
      }
      safety_my_standing: { Args: never; Returns: Json }
      safety_ops_appeals: {
        Args: never
        Returns: {
          appeal_id: string
          created_at: string
          excerpt: string
          rule: string
          target_id: string
          target_kind: string
        }[]
      }
      safety_ops_cases: {
        Args: never
        Returns: {
          campus_id: string
          case_id: string
          escalates: number
          excerpt: string
          keeps: number
          opened_at: string
          removes: number
          reports: number
          source: string
          target_kind: string
        }[]
      }
      safety_ops_decide_appeal: {
        Args: { p_appeal: string; p_restore: boolean }
        Returns: undefined
      }
      safety_ops_decide_case: {
        Args: { p_case: string; p_remove: boolean }
        Returns: undefined
      }
      safety_report: {
        Args: {
          p_also_block?: boolean
          p_id: string
          p_kind: string
          p_note?: string
          p_reason: string
        }
        Returns: Json
      }
      safety_unblock_user: { Args: { p_id: string }; Returns: undefined }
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
      save_spot: {
        Args: { p_id: string; p_saved: boolean }
        Returns: undefined
      }
      select_campus: { Args: { p_campus: string }; Returns: undefined }
      set_club_membership: {
        Args: { p_club: string; p_join: boolean }
        Returns: string
      }
      set_follow_notices: { Args: { p_follow: boolean }; Returns: undefined }
      set_ghost: { Args: { p_on: boolean }; Returns: Json }
      share_targets: { Args: never; Returns: Json }
      spark_connect: { Args: { p_id: string }; Returns: undefined }
      spark_deck: { Args: { p_intent: string }; Returns: Json }
      spark_invite_quota: { Args: never; Returns: Json }
      spark_invite_spots: { Args: never; Returns: Json }
      spark_invites_list: { Args: never; Returns: Json }
      spark_pass: { Args: { p_id: string }; Returns: undefined }
      spark_prefs_get: { Args: never; Returns: Json }
      spark_prefs_update: { Args: { p_patch: Json }; Returns: Json }
      spark_respond_invite: {
        Args: { p_id: string; p_reply: string; p_suggested_time?: string }
        Returns: undefined
      }
      spark_send_invite: {
        Args: {
          p_message?: string
          p_plan: string
          p_spot: string
          p_time: string
          p_to: string
        }
        Returns: Json
      }
      spot_detail: { Args: { p_id: string }; Returns: Json }
      squad_invite: { Args: { p_squad: string }; Returns: string }
      start_email_verification: {
        Args: { p_code: string; p_local: string; p_user: string }
        Returns: string
      }
      start_location_share: {
        Args: {
          p_lat: number
          p_lng: number
          p_minutes: number
          p_person_ids: string[]
        }
        Returns: Json
      }
      stop_location_share: { Args: never; Returns: Json }
      study_add_deadline: {
        Args: { p_due: string; p_meta: string; p_title: string; p_type: string }
        Returns: Json
      }
      study_adopt_timetable: { Args: { p_id: string }; Returns: Json }
      study_attendance: { Args: never; Returns: Json }
      study_confirm_deadline: { Args: { p_id: string }; Returns: Json }
      study_deadlines: { Args: never; Returns: Json }
      study_home: { Args: never; Returns: Json }
      study_list_notes: {
        Args: {
          p_exam_year?: number
          p_kind: string
          p_sort: string
          p_subject: string
          p_unit?: number
        }
        Returns: Json
      }
      study_mark_attendance: {
        Args: { p_mark: string; p_slot: string }
        Returns: Json
      }
      study_my_timetable: { Args: never; Returns: Json }
      study_my_uploads: { Args: never; Returns: Json }
      study_note: { Args: { p_note: string }; Returns: Json }
      study_saved_notes: { Args: never; Returns: Json }
      study_set_my_subject: {
        Args: { p_mine: boolean; p_subject: string }
        Returns: undefined
      }
      study_set_timetable_reminders: {
        Args: { p_on: boolean }
        Returns: undefined
      }
      study_subject: { Args: { p_subject: string }; Returns: Json }
      study_subjects: { Args: never; Returns: Json }
      study_timetables: { Args: never; Returns: Json }
      study_toggle_save: { Args: { p_note: string }; Returns: Json }
      study_toggle_upvote: { Args: { p_note: string }; Returns: Json }
      study_upload_begin: { Args: { p_input: Json }; Returns: Json }
      study_upload_finish: {
        Args: { p_folder: string; p_input: Json }
        Returns: Json
      }
      submit_id_verification: { Args: { p_path: string }; Returns: undefined }
      tea_add_comment: {
        Args: {
          p_anon: boolean
          p_body: string
          p_parent?: string
          p_post: string
        }
        Returns: Json
      }
      tea_add_to_story: { Args: { p_post: string }; Returns: Json }
      tea_appeal: { Args: { p_notice: string }; Returns: undefined }
      tea_communities: { Args: never; Returns: Json }
      tea_community: { Args: { p_community: string }; Returns: Json }
      tea_count_new: {
        Args: {
          p_scope: string
          p_scope_id: string
          p_since_ms: number
          p_topic: string
        }
        Returns: number
      }
      tea_create_post: {
        Args: { p_check_only?: boolean; p_input: Json }
        Returns: Json
      }
      tea_dismiss_notice: { Args: { p_notice: string }; Returns: undefined }
      tea_edit_held_post: {
        Args: { p_body: string; p_post: string }
        Returns: boolean
      }
      tea_expire_stories: { Args: never; Returns: number }
      tea_feed: {
        Args: {
          p_scope: string
          p_scope_id: string
          p_sort: string
          p_topic?: string
        }
        Returns: Json
      }
      tea_mark_story_seen: { Args: { p_author: string }; Returns: undefined }
      tea_media_id: {
        Args: { p_index: number; p_post: string }
        Returns: string
      }
      tea_my_moderation: { Args: never; Returns: Json }
      tea_my_status: { Args: never; Returns: Json }
      tea_new_upload: { Args: { p_content_type: string }; Returns: string }
      tea_post: { Args: { p_post: string }; Returns: Json }
      tea_reply_story: {
        Args: { p_story: string; p_text: string }
        Returns: Json
      }
      tea_set_membership: {
        Args: { p_community: string; p_join: boolean }
        Returns: Json
      }
      tea_stories: { Args: never; Returns: Json }
      tea_toggle_save: { Args: { p_post: string }; Returns: boolean }
      tea_vote: { Args: { p_post: string; p_value: number }; Returns: Json }
      tea_vote_comment: {
        Args: { p_comment: string; p_value: number }
        Returns: Json
      }
      tea_vote_poll: {
        Args: { p_option: string; p_post: string }
        Returns: Json
      }
      tea_vote_story_poll: {
        Args: { p_option: string; p_story: string }
        Returns: Json
      }
      verify_email_code: { Args: { p_code: string }; Returns: string }
      vote_spot_tag: {
        Args: { p_id: string; p_label: string; p_on: boolean }
        Returns: undefined
      }
      you_content: { Args: { p_tab: string }; Returns: Json }
      you_mark_notice_read: { Args: { p_id?: string }; Returns: undefined }
      you_notices: { Args: never; Returns: Json }
      you_profile: { Args: { p_user: string }; Returns: Json }
      you_search: { Args: { p_query: string }; Returns: Json }
      you_set_deletion: { Args: { p_on: boolean }; Returns: Json }
      you_settings: { Args: never; Returns: Json }
      you_unread_notices: { Args: never; Returns: number }
      you_update_settings: { Args: { p_patch: Json }; Returns: Json }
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
