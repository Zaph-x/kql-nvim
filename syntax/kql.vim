" Vim syntax file
" Language: Kusto Query Language (KQL)
" Maintainer: kql-nvim
" Latest Revision: 2026-02-27

if exists("b:current_syntax")
  finish
endif

let s:cpo_save = &cpo
set cpo&vim

" --- Comments ---
syn match kqlComment "//.*$" contains=kqlTodo
syn region kqlBlockComment start="/\*" end="\*/" contains=kqlTodo
syn keyword kqlTodo contained TODO FIXME XXX NOTE HACK BUG

" --- Strings ---
syn region kqlString start=+"+ skip=+\\\\\|\\"+ end=+"+ contains=kqlEscape
syn region kqlString start=+'+ skip=+\\\\\|\\'+ end=+'+ contains=kqlEscape
syn region kqlVerbatimString start=+@"+ end=+"+ skip=+""+ contains=kqlVerbatimEscape
syn region kqlVerbatimString start=+@'+ end=+'+ skip=+''+ contains=kqlVerbatimEscape
syn match kqlEscape contained +\\[\\'"nrt0abfv]+
syn match kqlVerbatimEscape contained +""+ 
syn match kqlVerbatimEscape contained +''+

" --- Numbers ---
syn match kqlNumber "\<\d\+\>"
syn match kqlNumber "\<\d\+\.\d*\>"
syn match kqlNumber "\<\.\d\+\>"
syn match kqlNumber "\<\d\+[eE][+-]\?\d\+\>"
syn match kqlNumber "\<\d\+\.\d*[eE][+-]\?\d\+\>"
syn match kqlNumber "\<0x[0-9a-fA-F]\+\>"
syn match kqlNumber "\<\d\+L\>"

" --- Time Literals ---
syn match kqlTimeLiteral "\<\d\+[dhms]\>"
syn match kqlTimeLiteral "\<\d\+\(ms\|us\|microsecond\|tick\|microseconds\|ticks\|milliseconds\|millisecond\|seconds\|second\|minutes\|minute\|hours\|hour\|days\|day\)\>"
syn match kqlTimeLiteral "\<ago\s*(\s*\d\+[dhms]\s*)"
syn match kqlTimeLiteral "\<ago\s*(\s*\d\+\.\d*[dhms]\s*)"

" --- Dynamic / JSON Literals ---
syn match kqlDynamic "\<dynamic\s*(" contains=kqlString,kqlNumber,kqlBoolean

" --- Boolean & Null ---
syn keyword kqlBoolean true false
syn keyword kqlNull null

" --- Types ---
syn keyword kqlType bool datetime dynamic guid int long real string timespan decimal
syn keyword kqlType time date

" --- Tabular Operators (primary KQL statements after pipe) ---
syn keyword kqlTabularOperator where project extend summarize join union
syn keyword kqlTabularOperator sort order top take limit count distinct
syn keyword kqlTabularOperator render evaluate parse mvexpand mv-expand mv-apply
syn keyword kqlTabularOperator make-series lookup invoke externaldata getschema
syn keyword kqlTabularOperator facet find search fork serialize range print datatable
syn keyword kqlTabularOperator project-away project-keep project-rename project-reorder
syn keyword kqlTabularOperator sample sample-distinct reduce top-nested consume
syn keyword kqlTabularOperator as partition scan
syn keyword kqlTabularOperator on by asc desc with

" --- Let / Set / Alias Statements ---
syn keyword kqlStatement let set alias
syn keyword kqlStatement restrict access to declare pattern query_parameters

" --- Join Kinds ---
syn match kqlJoinKind "\<kind\s*=\s*\(inner\|leftouter\|rightouter\|fullouter\|leftanti\|rightanti\|leftsemi\|rightsemi\|innerunique\|cross\)\>"

" --- Logical & Comparison Operators ---
syn keyword kqlLogical and or not between
syn keyword kqlLogical in has has_cs
syn keyword kqlLogical startswith startswith_cs
syn keyword kqlLogical endswith endswith_cs
syn keyword kqlLogical matches regex has_any has_all
syn match kqlLogical "\<contains\>"
syn match kqlLogical "\<contains_cs\>"
syn match kqlLogical "!in\>"
syn match kqlLogical "\<in\~"
syn match kqlLogical "!in\~"
syn match kqlLogical "!has\>"
syn match kqlLogical "!has_cs\>"
syn match kqlLogical "!contains\>"
syn match kqlLogical "!contains_cs\>"
syn match kqlLogical "!startswith\>"
syn match kqlLogical "!startswith_cs\>"
syn match kqlLogical "!endswith\>"
syn match kqlLogical "!endswith_cs\>"

" --- Aggregation Functions ---
syn keyword kqlAggFunction count countif dcount dcountif sum sumif avg avgif
syn keyword kqlAggFunction min minif max maxif percentile percentiles
syn keyword kqlAggFunction make_list make_set make_bag make_list_if make_set_if make_bag_if
syn keyword kqlAggFunction arg_max arg_min any anyif stdev stdevif variance varianceif
syn keyword kqlAggFunction binary_all_and binary_all_or binary_all_xor
syn keyword kqlAggFunction count_distinct avg_if sum_if max_if min_if
syn keyword kqlAggFunction hll hll_merge dcount_hll tdigest tdigest_merge
syn keyword kqlAggFunction percentile_tdigest buildschema

" --- Scalar Functions: String ---
syn keyword kqlFunction strlen substring tolower toupper trim trim_start trim_end
syn keyword kqlFunction replace replace_regex replace_string replace_strings
syn keyword kqlFunction split strcat strcat_delim extract extract_all
syn keyword kqlFunction parse_json parse_xml parse_url parse_urlquery parse_path
syn keyword kqlFunction parse_ipv4 parse_ipv6 parse_csv parse_command_line
syn keyword kqlFunction indexof indexof_regex countof reverse translate
syn keyword kqlFunction base64_encode_tostring base64_decode_tostring
syn keyword kqlFunction url_encode url_decode url_encode_component
syn keyword kqlFunction strcat_array string_size isempty isnotempty isnotnull isnull
syn keyword kqlFunction coalesce iff iif case has_any_index
syn keyword kqlFunction format_ipv4 format_ipv4_mask ipv4_compare ipv4_is_match
syn keyword kqlFunction ipv4_is_private ipv6_compare ipv6_is_match
syn keyword kqlFunction parse_version strcmp

" --- Scalar Functions: Conversion ---
syn keyword kqlFunction tostring toint tolong toreal todecimal todatetime totimespan
syn keyword kqlFunction tobool toguid tohex toboolean

" --- Scalar Functions: DateTime ---
syn keyword kqlFunction now ago datetime_add datetime_diff datetime_part
syn keyword kqlFunction dayofmonth dayofweek dayofyear
syn keyword kqlFunction getmonth getyear monthofyear weekofyear hourofday
syn keyword kqlFunction startofday startofweek startofmonth startofyear
syn keyword kqlFunction endofday endofweek endofmonth endofyear
syn keyword kqlFunction format_datetime format_timespan make_datetime make_timespan
syn keyword kqlFunction unixtime_seconds_todatetime unixtime_milliseconds_todatetime
syn keyword kqlFunction unixtime_microseconds_todatetime unixtime_nanoseconds_todatetime
syn keyword kqlFunction datetime_utc_to_local datetime_local_to_utc

" --- Scalar Functions: Math ---
syn keyword kqlFunction abs ceiling floor round sign pow sqrt log log2 log10
syn keyword kqlFunction exp exp2 exp10 gamma loggamma pi cos sin tan acos asin atan atan2
syn keyword kqlFunction degrees radians isnan isinf isfinite
syn keyword kqlFunction bin bin_at bin_auto
syn keyword kqlFunction rand beta_cdf beta_inv beta_pdf welch_test

" --- Scalar Functions: Dynamic/Array/Bag ---
syn keyword kqlFunction todynamic dynamic_to_json array_length array_slice array_sort_asc
syn keyword kqlFunction array_sort_desc array_concat array_iff array_index_of array_sum
syn keyword kqlFunction array_rotate_left array_rotate_right array_reverse array_shift_left
syn keyword kqlFunction array_shift_right array_split treepath set_difference
syn keyword kqlFunction set_has_element set_intersect set_union
syn keyword kqlFunction pack pack_all pack_array bag_keys bag_merge bag_remove_keys
syn keyword kqlFunction bag_pack bag_has_key bag_zip zip jaccard_index

" --- Scalar Functions: Hash/Encoding ---
syn keyword kqlFunction hash hash_sha256 hash_sha1 hash_md5 hash_combine hash_many
syn keyword kqlFunction binary_and binary_or binary_xor binary_not binary_shift_left
syn keyword kqlFunction binary_shift_right zlib_compress_to_base64_string
syn keyword kqlFunction zlib_decompress_from_base64_string gzip_compress_to_base64_string
syn keyword kqlFunction gzip_decompress_from_base64_string

" --- Scalar Functions: Geo ---
syn keyword kqlFunction geo_point_in_circle geo_point_in_polygon geo_point_to_geohash
syn keyword kqlFunction geo_geohash_to_central_point geo_distance_2points
syn keyword kqlFunction geo_point_to_s2cell geo_s2cell_to_central_point

" --- Scalar Functions: Misc ---
syn keyword kqlFunction extent_id extent_tags ingestion_time cursor_after cursor_before_or_at
syn keyword kqlFunction current_principal current_principal_details current_principal_is_member_of
syn keyword kqlFunction activity_counts_metrics activity_engagement activity_metrics
syn keyword kqlFunction new_activity_metrics active_users_count funnel_sequence
syn keyword kqlFunction funnel_sequence_completion sliding_window_counts
syn keyword kqlFunction row_number row_cumsum row_rank row_window_session prev next
syn keyword kqlFunction materialize toscalar

" --- Special Operators / Plugins ---
syn keyword kqlPlugin autocluster bag_unpack basket cosmosdb_sql_request
syn keyword kqlPlugin diffpatterns http_request http_request_post narrow
syn keyword kqlPlugin pivot preview rolling_percentile schema_merge
syn keyword kqlPlugin sequence_detect sql_request R python
syn keyword kqlPlugin series_decompose series_decompose_anomalies series_decompose_forecast
syn keyword kqlPlugin series_fir series_fit_2lines series_fit_line series_fit_poly
syn keyword kqlPlugin series_iir series_outliers series_pearson_correlation
syn keyword kqlPlugin series_periods_detect series_periods_validate series_seasonal
syn keyword kqlPlugin series_stats series_stats_dynamic

" --- Render Options ---
syn keyword kqlRender timechart barchart piechart scatterchart areachart
syn keyword kqlRender columnchart ladderchart pivotchart linechart
syn keyword kqlRender stackedareachart anomalychart table card
syn keyword kqlRender treemap

" --- Pipe operator ---
syn match kqlPipe "|"

" --- Operators ---
syn match kqlOperator "=="
syn match kqlOperator "!="
syn match kqlOperator "<>"
syn match kqlOperator "\V=~"
syn match kqlOperator "\V!~"
syn match kqlOperator ">="
syn match kqlOperator "<="
syn match kqlOperator ">"
syn match kqlOperator "<"
syn match kqlOperator "+"
syn match kqlOperator "-"
syn match kqlOperator "\*"
syn match kqlOperator "/"
syn match kqlOperator "%"
syn match kqlOperator "\.\."

" --- Column reference after dot (e.g., Properties.Message) ---
syn match kqlDotAccess "\.\w\+"

" --- Table name at start of query (capitalized identifier at line start or after let = ) ---
syn match kqlTableName "^\s*\zs\u\w*" 
syn match kqlTableName "\<let\s\+\w\+\s*=\s*\zs\u\w*"

" --- Highlight linking ---
hi def link kqlComment Comment
hi def link kqlBlockComment Comment
hi def link kqlTodo Todo
hi def link kqlString String
hi def link kqlVerbatimString String
hi def link kqlEscape SpecialChar
hi def link kqlVerbatimEscape SpecialChar
hi def link kqlNumber Number
hi def link kqlTimeLiteral Constant
hi def link kqlBoolean Boolean
hi def link kqlNull Constant
hi def link kqlType Type
hi def link kqlTabularOperator Keyword
hi def link kqlStatement Statement
hi def link kqlJoinKind Special
hi def link kqlLogical Conditional
hi def link kqlAggFunction Function
hi def link kqlFunction Function
hi def link kqlPlugin PreProc
hi def link kqlRender Special
hi def link kqlPipe Operator
hi def link kqlOperator Operator
hi def link kqlDynamic Type
hi def link kqlDotAccess Identifier
hi def link kqlTableName Bold

let b:current_syntax = "kql"

let &cpo = s:cpo_save
unlet s:cpo_save
