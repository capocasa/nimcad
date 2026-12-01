#version 450
layout(location = 0) in vec3 inNormal;
layout(location = 1) in vec3 inViewPos;
layout(location = 0) out vec4 outColor;

void main() {
  vec3 n = normalize(inNormal);
  if (!gl_FrontFacing) n = -n;
  vec3 lightDir = normalize(vec3(0.4, -0.35, 0.85));
  vec3 viewDir = normalize(vec3(0.0, 0.0, 1.0));
  float diff = max(dot(n, lightDir), 0.0);
  vec3 h = normalize(lightDir + viewDir);
  float spec = pow(max(dot(n, h), 0.0), 32.0);
  vec3 base = vec3(0.72, 0.78, 0.86);
  vec3 col = base * (0.18 + 0.72 * diff) + vec3(0.9) * spec * 0.35;
  outColor = vec4(col, 1.0);
}
