-- Custom SQL service policy: deny requests to the external agent that mention order A200.
-- Runs at both phases; only the request ('request' = input / pre_call) branch can deny.
-- __POLICY_FUNCTION__ is replaced by scripts/24_trackB_create_policy_function.sh
CREATE OR REPLACE FUNCTION __POLICY_FUNCTION__(event VARIANT)
RETURNS VARIANT
LANGUAGE SQL
COMMENT 'Service policy: deny requests to the external agent that mention order A200 (under dispute)'
RETURN
  CASE
    WHEN event:type::string = 'request'
      AND CONTAINS(LOWER(event:context.message::string), 'a200')
    THEN to_variant_object(named_struct('result', 'DENY', 'reason', 'Order A200 is under legal dispute; the ops agent may not discuss it.'))
    ELSE to_variant_object(named_struct('result', 'ALLOW', 'reason', ''))
  END
