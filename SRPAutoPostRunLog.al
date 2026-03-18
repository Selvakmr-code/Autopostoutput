// ============================================================
// FILE   : SRPAutoPostRunLog.al
// OBJECT : Table 80102  "SRP Auto Post Run Log"
//          Page  80102  "SRP Auto Post Run Log"
// PURPOSE: Stores one record per auto-post run so you can
//          review run history directly in Business Central.
//
// COLUMNS:
//   Entry No.          – auto-incrementing unique key
//   Run DateTime       – when the run started
//   Lines Checked      – total Output Journal lines found
//   Lines Posted       – lines successfully posted
//   Lines Failed       – lines that errored or were skipped
// ============================================================
namespace DefaultPublisher.Autopostoutput;

// ------------------------------------------------------------
// TABLE
// ------------------------------------------------------------
table 80102 "SRP Auto Post Run Log"
{
    Caption = 'SRP Auto Post Run Log';
    DataClassification = SystemMetadata;

    fields
    {
        field(1; "Entry No."; Integer)
        {
            Caption = 'Entry No.';
            DataClassification = SystemMetadata;
        }
        field(2; "Run DateTime"; DateTime)
        {
            Caption = 'Run DateTime';
            DataClassification = SystemMetadata;
        }
        field(3; "Lines Checked"; Integer)
        {
            Caption = 'Lines Checked';
            DataClassification = SystemMetadata;
        }
        field(4; "Lines Posted"; Integer)
        {
            Caption = 'Lines Posted';
            DataClassification = SystemMetadata;
        }
        field(5; "Lines Failed"; Integer)
        {
            Caption = 'Lines Failed';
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

// ------------------------------------------------------------
// PAGE
// ------------------------------------------------------------
page 80102 "SRP Auto Post Run Log"
{
    Caption = 'SRP Auto Post Run Log';
    PageType = List;
    SourceTable = "SRP Auto Post Run Log";
    ApplicationArea = All;
    UsageCategory = Lists;
    Editable = false;

    layout
    {
        area(Content)
        {
            repeater(Runs)
            {
                field("Run DateTime"; Rec."Run DateTime")
                {
                    ApplicationArea = All;
                    ToolTip = 'Date and time the auto-post run started.';
                }
                field("Lines Checked"; Rec."Lines Checked")
                {
                    ApplicationArea = All;
                    ToolTip = 'Total Output Journal lines found in the batch.';
                }
                field("Lines Posted"; Rec."Lines Posted")
                {
                    ApplicationArea = All;
                    ToolTip = 'Lines that were successfully posted.';
                }
                field("Lines Failed"; Rec."Lines Failed")
                {
                    ApplicationArea = All;
                    ToolTip = 'Lines that failed validation or posting. See SRP Output Post Error Log for details.';
                }
                field("Entry No."; Rec."Entry No.")
                {
                    ApplicationArea = All;
                    ToolTip = 'Unique run entry number.';
                }
            }
        }
    }
}
