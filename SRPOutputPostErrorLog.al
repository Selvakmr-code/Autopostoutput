// ============================================================
// FILE   : SRPOutputPostErrorLog.al
// OBJECT : Table 80101  "SRP Output Post Error Log"
// PURPOSE: Persistent table that stores every failed or skipped
//          Output Journal line from each auto-post run.
//          Use Page 80101 "SRP Output Post Error Log" to view entries.
//
// FIELDS : Capture full context of every failed or skipped line
//          so the summary / notification has actionable details.
// ============================================================
namespace DefaultPublisher.Autopostoutput;

table 80101 "SRP Output Post Error Log"
{
    Caption = 'SRP Output Post Error Log';
    DataClassification = CustomerContent;

    fields
    {
        // Primary key – incremented manually by CollectError()
        field(1; "Entry No."; Integer)
        {
            Caption = 'Entry No.';
            DataClassification = SystemMetadata;
        }

        // Line No. from the Item Journal Line record
        field(2; "Line No."; Integer)
        {
            Caption = 'Line No.';
            DataClassification = SystemMetadata;
        }

        // Item that failed or was skipped
        field(3; "Item No."; Code[20])
        {
            Caption = 'Item No.';
            DataClassification = CustomerContent;
        }

        // Document No. from the journal line (if populated)
        field(4; "Document No."; Code[20])
        {
            Caption = 'Document No.';
            DataClassification = CustomerContent;
        }

        // Production Order No. – mapped from "Order No." on Item Journal Line
        field(5; "Prod. Order No."; Code[20])
        {
            Caption = 'Prod. Order No.';
            DataClassification = CustomerContent;
        }

        // Quantity from the journal line at time of error
        field(6; Quantity; Decimal)
        {
            Caption = 'Quantity';
            DataClassification = CustomerContent;
        }

        // Posting Date from the journal line
        field(7; "Posting Date"; Date)
        {
            Caption = 'Posting Date';
            DataClassification = CustomerContent;
        }

        // Location Code from the journal line
        field(8; "Location Code"; Code[10])
        {
            Caption = 'Location Code';
            DataClassification = CustomerContent;
        }

        // Full BC error message (truncated to 2048 chars if needed)
        field(9; "Error Message"; Text[2048])
        {
            Caption = 'Error Message';
            DataClassification = CustomerContent;
        }

        // 'Validation' = failed pre-check before posting was attempted
        // 'Posting'    = failed during actual posting attempt
        field(10; Stage; Text[20])
        {
            Caption = 'Stage';
            DataClassification = SystemMetadata;
        }

        // DateTime stamp of the auto-post run that produced this error.
        // Used to filter BuildSummary() to the current run only.
        field(11; "Run DateTime"; DateTime)
        {
            Caption = 'Run DateTime';
            DataClassification = SystemMetadata;
        }
    }

    keys
    {
        key(PK; "Entry No.")
        {
            Clustered = true;
        }
    }
}
