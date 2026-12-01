## Minimal Vulkan triangle-mesh renderer for the nimcad live viewer.
## Linux/X11: creates an Xlib surface on the windy window's X window.
## Meshes are flat vertex lists (pos + face normal); MVP via push constants.

import std/[os]
import vmath
import vk14
import ../src/nimcad/preview
import ../src/nimcad/render as nrender

{.passL: "-lvulkan -lX11".}

proc xOpenDisplay(name: cstring): pointer
  {.importc: "XOpenDisplay", header: "<X11/Xlib.h>".}
proc xCloseDisplay(dpy: pointer)
  {.importc: "XCloseDisplay", header: "<X11/Xlib.h>".}

type
  Vertex = object
    pos: array[3, float32]
    normal: array[3, float32]

  PushConstants = object
    mvp: array[16, float32]
    model: array[16, float32]

  VkRenderer* = object
    dpy: pointer
    instance: VkInstance
    pdev: VkPhysicalDevice
    device: VkDevice
    graphicsQueue: VkQueue
    queueFamily: uint32
    surface: VkSurfaceKHR
    swapchain: VkSwapchainKHR
    swapImages: seq[VkImage]
    swapViews: seq[VkImageView]
    swapFormat: VkFormat
    extent*: VkExtent2D
    depthImage: VkImage
    depthMemory: VkDeviceMemory
    depthView: VkImageView
    renderPass: VkRenderPass
    framebuffers: seq[VkFramebuffer]
    pipeline: VkPipeline
    pipelineLayout: VkPipelineLayout
    vertexBuffer: VkBuffer
    vertexMemory: VkDeviceMemory
    vertexCount: uint32
    commandPool: VkCommandPool
    commandBuffers: array[2, VkCommandBuffer]
    imageAvailable: array[2, VkSemaphore]
    renderFinished: seq[VkSemaphore] # one per swapchain image
    inFlight: array[2, VkFence]
    frame*: int

proc check(r: VkResult, msg: string) =
  if r.int32 != 0:
    raise newException(Exception, msg & " (VkResult " & $r.int32 & ")")

proc meshToVertices(mesh: nrender.TriMesh): seq[Vertex] =
  result = newSeqOfCap[Vertex](mesh.tris.len * 3)
  for (a, b, c) in mesh.tris:
    let
      ax = a.x.float32
      ay = a.y.float32
      az = a.z.float32
      bx = b.x.float32
      by = b.y.float32
      bz = b.z.float32
      cx = c.x.float32
      cy = c.y.float32
      cz = c.z.float32
    var
      ux = (b.x - a.x).float32
      uy = (b.y - a.y).float32
      uz = (b.z - a.z).float32
      vx = (c.x - a.x).float32
      vy = (c.y - a.y).float32
      vz = (c.z - a.z).float32
      nx = uy * vz - uz * vy
      ny = uz * vx - ux * vz
      nz = ux * vy - uy * vx
      len = sqrt(nx * nx + ny * ny + nz * nz)
    if len > 0: nx /= len; ny /= len; nz /= len
    for p in [(ax, ay, az), (bx, by, bz), (cx, cy, cz)]:
      result.add Vertex(pos: [p[0], p[1], p[2]], normal: [nx, ny, nz])

proc findMemoryType(r: VkRenderer, typeBits: uint32,
    props: uint32): uint32 =
  var memProps: VkPhysicalDeviceMemoryProperties
  vkGetPhysicalDeviceMemoryProperties(r.pdev, memProps.addr)
  for i in 0 ..< memProps.memoryTypeCount:
    if (typeBits and (1'u32 shl i)) != 0 and
        (memProps.memoryTypes[i].propertyFlags.uint32 and props) == props:
      return i.uint32
  raise newException(Exception, "no suitable vulkan memory type")

proc loadShader(r: VkRenderer, path: string): VkShaderModule =
  let code = readFile(path)
  var ci = VkShaderModuleCreateInfo(
    sType: VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO,
    codeSize: cast[csize_t](code.len),
    pCode: cast[ptr uint32](code[0].unsafeAddr))
  check vkCreateShaderModule(r.device, ci.addr, nil, result.addr),
    "vkCreateShaderModule " & path

# ------------------------------------------------------------------ swapchain

proc createSwapchain(r: var VkRenderer) =
  var caps: VkSurfaceCapabilitiesKHR
  check vkGetPhysicalDeviceSurfaceCapabilitiesKHR(r.pdev, r.surface, caps.addr),
    "surface caps"
  var formatCount: uint32
  check vkGetPhysicalDeviceSurfaceFormatsKHR(
    r.pdev, r.surface, formatCount.addr, nil), "surface formats"
  var formats = newSeq[VkSurfaceFormatKHR](formatCount)
  check vkGetPhysicalDeviceSurfaceFormatsKHR(
    r.pdev, r.surface, formatCount.addr, formats[0].addr), "surface formats"
  var format = formats[0]
  for f in formats:
    if f.format == VK_FORMAT_B8G8R8A8_UNORM and
        f.colorSpace == VK_COLOR_SPACE_SRGB_NONLINEAR_KHR:
      format = f
      break

  r.extent = caps.currentExtent
  if r.extent.width == 0 or r.extent.height == 0:
    return

  var imageCount = max(caps.minImageCount + 1, 3'u32)
  if caps.maxImageCount != 0 and imageCount > caps.maxImageCount:
    imageCount = caps.maxImageCount
  var ci = VkSwapchainCreateInfoKHR(
    sType: VK_STRUCTURE_TYPE_SWAPCHAIN_CREATE_INFO_KHR,
    surface: r.surface,
    minImageCount: imageCount,
    imageFormat: format.format,
    imageColorSpace: format.colorSpace,
    imageExtent: r.extent,
    imageArrayLayers: 1,
    imageUsage: VkImageUsageFlags(VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT),
    imageSharingMode: VK_SHARING_MODE_EXCLUSIVE,
    preTransform: caps.currentTransform,
    compositeAlpha: 1'u32, # opaque
    presentMode: VK_PRESENT_MODE_FIFO_KHR,
    clipped: 1)
  check vkCreateSwapchainKHR(r.device, ci.addr, nil, r.swapchain.addr), "swapchain"
  r.swapFormat = format.format

  var n: uint32
  check vkGetSwapchainImagesKHR(r.device, r.swapchain, n.addr, nil), "swap images"
  r.swapImages.setLen(n)
  check vkGetSwapchainImagesKHR(r.device, r.swapchain, n.addr,
    r.swapImages[0].addr), "swap images"
  r.swapViews.setLen(n)
  for i in 0 ..< int(n):
    var vi = VkImageViewCreateInfo(
      sType: VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO,
      image: r.swapImages[i],
      viewType: VK_IMAGE_VIEW_TYPE_2D,
      format: r.swapFormat,
      subresourceRange: VkImageSubresourceRange(
        aspectMask: VkImageAspectFlags(VK_IMAGE_ASPECT_COLOR_BIT),
        levelCount: 1, layerCount: 1))
    check vkCreateImageView(r.device, vi.addr, nil, r.swapViews[i].addr), "swap view"

proc destroySwapchainResources(r: var VkRenderer) =
  for fb in r.framebuffers:
    vkDestroyFramebuffer(r.device, fb, nil)
  r.framebuffers = @[]
  for v in r.swapViews:
    vkDestroyImageView(r.device, v, nil)
  r.swapViews.setLen(0)
  if r.swapchain.int64 != 0:
    vkDestroySwapchainKHR(r.device, r.swapchain, nil)
    r.swapchain = VkSwapchainKHR(0)
  if r.depthView.int64 != 0: vkDestroyImageView(r.device, r.depthView, nil)
  if r.depthImage.int64 != 0: vkDestroyImage(r.device, r.depthImage, nil)
  if r.depthMemory.int64 != 0: vkFreeMemory(r.device, r.depthMemory, nil)
  r.depthView = VkImageView(0)
  r.depthImage = VkImage(0)
  r.depthMemory = VkDeviceMemory(0)

proc createDepthResources(r: var VkRenderer) =
  var props: VkFormatProperties
  vkGetPhysicalDeviceFormatProperties(
    r.pdev, VK_FORMAT_D32_SFLOAT, props.addr)
  let format =
    if (props.optimalTilingFeatures.uint32 and 1'u32) != 0: VK_FORMAT_D32_SFLOAT
    else: VK_FORMAT_D24_UNORM_S8_UINT
  var ci = VkImageCreateInfo(
    sType: VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO,
    imageType: VK_IMAGE_TYPE_2D,
    format: format,
    extent: VkExtent3D(width: r.extent.width, height: r.extent.height, depth: 1),
    mipLevels: 1, arrayLayers: 1,
    samples: VK_SAMPLE_COUNT_1_BIT,
    tiling: VK_IMAGE_TILING_OPTIMAL,
    usage: VkImageUsageFlags(VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT),
    sharingMode: VK_SHARING_MODE_EXCLUSIVE,
    initialLayout: VK_IMAGE_LAYOUT_UNDEFINED)
  check vkCreateImage(r.device, ci.addr, nil, r.depthImage.addr), "depth image"
  var reqs: VkMemoryRequirements
  vkGetImageMemoryRequirements(r.device, r.depthImage, reqs.addr)
  var ai = VkMemoryAllocateInfo(
    sType: VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO,
    allocationSize: reqs.size,
    memoryTypeIndex: r.findMemoryType(reqs.memoryTypeBits,
      VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT))
  check vkAllocateMemory(r.device, ai.addr, nil, r.depthMemory.addr), "depth mem"
  check vkBindImageMemory(r.device, r.depthImage, r.depthMemory, 0), "depth bind"
  var vi = VkImageViewCreateInfo(
    sType: VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO,
    image: r.depthImage,
    viewType: 1'u32, # 2D
    format: format,
    subresourceRange: VkImageSubresourceRange(
      aspectMask: VkImageAspectFlags(VK_IMAGE_ASPECT_DEPTH_BIT), levelCount: 1, layerCount: 1))
  check vkCreateImageView(r.device, vi.addr, nil, r.depthView.addr), "depth view"

proc createFramebuffers(r: var VkRenderer) =
  r.framebuffers.setLen(r.swapViews.len)
  for i in 0 ..< r.swapViews.len:
    var attach = [r.swapViews[i], r.depthView]
    var ci = VkFramebufferCreateInfo(
      sType: VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO,
      renderPass: r.renderPass,
      attachmentCount: 2,
      pAttachments: attach[0].addr,
      width: r.extent.width, height: r.extent.height, layers: 1)
    check vkCreateFramebuffer(r.device, ci.addr, nil, r.framebuffers[i].addr),
      "framebuffer"

# ------------------------------------------------------------------- pipeline

proc createRenderPass(r: var VkRenderer) =
  var props: VkFormatProperties
  vkGetPhysicalDeviceFormatProperties(r.pdev, VK_FORMAT_D32_SFLOAT, props.addr)
  let depthFormat =
    if (props.optimalTilingFeatures.uint32 and 1'u32) != 0: VK_FORMAT_D32_SFLOAT
    else: VK_FORMAT_D24_UNORM_S8_UINT
  var attachments = [
    VkAttachmentDescription(
      format: r.swapFormat,
      samples: VK_SAMPLE_COUNT_1_BIT,
      loadOp: VK_ATTACHMENT_LOAD_OP_CLEAR,
      storeOp: VK_ATTACHMENT_STORE_OP_STORE,
      stencilLoadOp: VK_ATTACHMENT_LOAD_OP_DONT_CARE,
      stencilStoreOp: VK_ATTACHMENT_STORE_OP_DONT_CARE,
      initialLayout: VK_IMAGE_LAYOUT_UNDEFINED,
      finalLayout: VK_IMAGE_LAYOUT_PRESENT_SRC_KHR),
    VkAttachmentDescription( # depth, inverse-Z
      format: depthFormat,
      samples: VK_SAMPLE_COUNT_1_BIT,
      loadOp: VK_ATTACHMENT_LOAD_OP_CLEAR,
      storeOp: VK_ATTACHMENT_STORE_OP_DONT_CARE,
      stencilLoadOp: VK_ATTACHMENT_LOAD_OP_DONT_CARE,
      stencilStoreOp: VK_ATTACHMENT_STORE_OP_DONT_CARE,
      initialLayout: VK_IMAGE_LAYOUT_UNDEFINED,
      finalLayout: VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL)]
  var colorRef = VkAttachmentReference(attachment: 0,
    layout: VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL)
  var depthRef = VkAttachmentReference(attachment: 1,
    layout: VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL)
  var subpass = VkSubpassDescription(
    pipelineBindPoint: VK_PIPELINE_BIND_POINT_GRAPHICS,
    colorAttachmentCount: 1, pColorAttachments: colorRef.addr,
    pDepthStencilAttachment: depthRef.addr)
  var deps = [
    VkSubpassDependency( # depth between overlapping subpasses of this pass
      srcSubpass: 0, dstSubpass: 0,
      srcStageMask: VkPipelineStageFlags(VK_PIPELINE_STAGE_LATE_FRAGMENT_TESTS_BIT),
      dstStageMask: VkPipelineStageFlags(VK_PIPELINE_STAGE_EARLY_FRAGMENT_TESTS_BIT),
      srcAccessMask: VkAccessFlags(VK_ACCESS_DEPTH_STENCIL_ATTACHMENT_WRITE_BIT),
      dstAccessMask: VkAccessFlags(VK_ACCESS_DEPTH_STENCIL_ATTACHMENT_READ_BIT),
      dependencyFlags: VkDependencyFlags(VK_DEPENDENCY_BY_REGION_BIT)),
    VkSubpassDependency( # wait for image acquire
      srcSubpass: high(uint32), dstSubpass: 0,
      srcStageMask: VkPipelineStageFlags(VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT),
      dstStageMask: VkPipelineStageFlags(VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT),
      srcAccessMask: VkAccessFlags(0),
      dstAccessMask: VkAccessFlags(VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT)),
    VkSubpassDependency( # render must finish before present
      srcSubpass: 0, dstSubpass: high(uint32),
      srcStageMask: VkPipelineStageFlags(VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT),
      dstStageMask: VkPipelineStageFlags(VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT),
      srcAccessMask: VkAccessFlags(VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT),
      dstAccessMask: VkAccessFlags(0))]
  var ci = VkRenderPassCreateInfo(
    sType: VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO,
    attachmentCount: 2, pAttachments: attachments[0].addr,
    subpassCount: 1, pSubpasses: subpass.addr,
    dependencyCount: 3, pDependencies: deps[0].addr)
  check vkCreateRenderPass(r.device, ci.addr, nil, r.renderPass.addr), "render pass"

proc createPipeline(r: var VkRenderer) =
  var vs = r.loadShader(currentSourcePath.parentDir / "shaders" / "tri.vert.spv")
  var fs = r.loadShader(currentSourcePath.parentDir / "shaders" / "tri.frag.spv")

  var stages = [
    VkPipelineShaderStageCreateInfo(
      sType: VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO,
      stage: VK_SHADER_STAGE_VERTEX_BIT, module: vs, pName: "main"),
    VkPipelineShaderStageCreateInfo(
      sType: VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO,
      stage: VK_SHADER_STAGE_FRAGMENT_BIT, module: fs, pName: "main")]

  var binding = VkVertexInputBindingDescription(
    binding: 0, stride: uint32(sizeof(Vertex)), inputRate: 0) # per-vertex
  var attrs = [
    VkVertexInputAttributeDescription(
      location: 0, binding: 0, format: VK_FORMAT_R32G32B32_SFLOAT, offset: 0),
    VkVertexInputAttributeDescription(
      location: 1, binding: 0, format: VK_FORMAT_R32G32B32_SFLOAT, offset: 12)]
  var vertexInput = VkPipelineVertexInputStateCreateInfo(
    sType: VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO,
    vertexBindingDescriptionCount: 1,
    pVertexBindingDescriptions: binding.addr,
    vertexAttributeDescriptionCount: 2,
    pVertexAttributeDescriptions: attrs[0].addr)
  var inputAsm = VkPipelineInputAssemblyStateCreateInfo(
    sType: VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO,
    topology: VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST)
  var viewport = VkViewport(
    x: 0, y: 0,
    width: r.extent.width.float32, height: r.extent.height.float32,
    minDepth: 0.0, maxDepth: 1.0)
  var scissor = VkRect2D(
    offset: VkOffset2D(x: 0, y: 0),
    extent: VkExtent2D(width: r.extent.width, height: r.extent.height))
  var viewportState = VkPipelineViewportStateCreateInfo(
    sType: VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO,
    viewportCount: 1, pViewports: viewport.addr,
    scissorCount: 1, pScissors: scissor.addr)
  var raster = VkPipelineRasterizationStateCreateInfo(
    sType: VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO,
    polygonMode: VK_POLYGON_MODE_FILL,
    cullMode: VkCullModeFlags(VK_CULL_MODE_NONE), # keep all faces
    frontFace: VK_FRONT_FACE_COUNTER_CLOCKWISE,
    lineWidth: 1.0)
  var multisample = VkPipelineMultisampleStateCreateInfo(
    sType: VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO,
    rasterizationSamples: VK_SAMPLE_COUNT_1_BIT)
  var depthStencil = VkPipelineDepthStencilStateCreateInfo(
    sType: VK_STRUCTURE_TYPE_PIPELINE_DEPTH_STENCIL_STATE_CREATE_INFO,
    depthTestEnable: 1, depthWriteEnable: 1,
    depthCompareOp: VK_COMPARE_OP_LESS, # clear to 1
    minDepthBounds: 0.0, maxDepthBounds: 1.0)
  var dynStates = [VK_DYNAMIC_STATE_VIEWPORT, VK_DYNAMIC_STATE_SCISSOR]
  var dynamic = VkPipelineDynamicStateCreateInfo(
    sType: VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO,
    dynamicStateCount: 2, pDynamicStates: dynStates[0].addr)
  var blendAttach = VkPipelineColorBlendAttachmentState(
    colorWriteMask: VkColorComponentFlags(0xf'u32))
  var blend = VkPipelineColorBlendStateCreateInfo(
    sType: VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO,
    attachmentCount: 1, pAttachments: blendAttach.addr)

  var pcRange = VkPushConstantRange(
    stageFlags: VkShaderStageFlags(VK_SHADER_STAGE_VERTEX_BIT), offset: 0, size: 128)
  var layoutCi = VkPipelineLayoutCreateInfo(
    sType: VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO,
    pushConstantRangeCount: 1, pPushConstantRanges: pcRange.addr)
  check vkCreatePipelineLayout(r.device, layoutCi.addr, nil,
    r.pipelineLayout.addr), "pipeline layout"

  var gpci = VkGraphicsPipelineCreateInfo(
    sType: VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO,
    stageCount: 2, pStages: stages[0].addr,
    pVertexInputState: vertexInput.addr,
    pInputAssemblyState: inputAsm.addr,
    pViewportState: viewportState.addr,
    pRasterizationState: raster.addr,
    pMultisampleState: multisample.addr,
    pDepthStencilState: depthStencil.addr,
    pColorBlendState: blend.addr,
    pDynamicState: dynamic.addr,
    layout: r.pipelineLayout,
    renderPass: r.renderPass,
    subpass: 0)
  check vkCreateGraphicsPipelines(r.device, VkPipelineCache(0), 1, gpci.addr,
    nil, r.pipeline.addr), "graphics pipeline"
  vkDestroyShaderModule(r.device, vs, nil)
  vkDestroyShaderModule(r.device, fs, nil)

# ------------------------------------------------------------------- vertexbuf

proc uploadMesh*(r: var VkRenderer, mesh: nrender.TriMesh) =
  let verts = meshToVertices(mesh)
  r.vertexCount = verts.len.uint32
  if verts.len == 0:
    return
  let size = VkDeviceSize(verts.len * sizeof(Vertex))
  var cb = VkBufferCreateInfo(
    sType: VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO,
    size: size,
    usage: VkBufferUsageFlags(VK_BUFFER_USAGE_VERTEX_BUFFER_BIT),
    sharingMode: VK_SHARING_MODE_EXCLUSIVE)
  var buf = VkBuffer(0)
  var mem = VkDeviceMemory(0)
  check vkCreateBuffer(r.device, cb.addr, nil, buf.addr), "vertex buffer"
  var reqs: VkMemoryRequirements
  vkGetBufferMemoryRequirements(r.device, buf, reqs.addr)
  var ai = VkMemoryAllocateInfo(
    sType: VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO,
    allocationSize: reqs.size,
    memoryTypeIndex: r.findMemoryType(reqs.memoryTypeBits,
      VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT or
      VK_MEMORY_PROPERTY_HOST_COHERENT_BIT))
  check vkAllocateMemory(r.device, ai.addr, nil, mem.addr), "vertex mem"
  var data: pointer
  check vkMapMemory(r.device, mem, VkDeviceSize(0), size,
    VkMemoryMapFlags(0), data.addr), "vertex map"
  copyMem(data, verts[0].unsafeAddr, int(size))
  vkUnmapMemory(r.device, mem)
  check vkBindBufferMemory(r.device, buf, mem, 0), "vertex bind"

  # swap in under device idle; meshes reload rarely and atomically
  check vkDeviceWaitIdle(r.device), "wait idle before mesh swap"
  if r.vertexBuffer.int64 != 0:
    vkDestroyBuffer(r.device, r.vertexBuffer, nil)
  if r.vertexMemory.int64 != 0:
    vkFreeMemory(r.device, r.vertexMemory, nil)
  r.vertexBuffer = buf
  r.vertexMemory = mem

# -------------------------------------------------------------------- drawing

proc recordCommandBuffer(r: VkRenderer, cb: VkCommandBuffer, imageIndex: uint32,
    pc: var PushConstants) =
  discard vkResetCommandBuffer(cb, VkCommandBufferResetFlags(0))
  var beginInfo = VkCommandBufferBeginInfo(
    sType: VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO)
  check vkBeginCommandBuffer(cb, beginInfo.addr), "begin cmd"
  var clearColor = VkClearColorValue(float32: [0.09, 0.10, 0.12, 1.0])
  var clearDepth = VkClearDepthStencilValue(depth: 1.0)
  var clearValues = [
    VkClearValue(color: clearColor),
    VkClearValue(depthStencil: clearDepth)]
  var rpBegin = VkRenderPassBeginInfo(
    sType: VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO,
    renderPass: r.renderPass,
    framebuffer: r.framebuffers[imageIndex],
    renderArea: VkRect2D(
      offset: VkOffset2D(x: 0, y: 0),
      extent: VkExtent2D(width: r.extent.width, height: r.extent.height)),
    clearValueCount: 2, pClearValues: clearValues[0].addr)
  vkCmdBeginRenderPass(cb, rpBegin.addr, 0'u32) # inline
  vkCmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, r.pipeline)
  if r.vertexCount > 0:
    var offset: VkDeviceSize = 0
    var buf = r.vertexBuffer
    var vp = VkViewport(x: 0, y: 0,
      width: r.extent.width.float32, height: r.extent.height.float32,
      minDepth: 0.0, maxDepth: 1.0)
    var sc = VkRect2D(offset: VkOffset2D(x: 0, y: 0),
      extent: VkExtent2D(width: r.extent.width, height: r.extent.height))
    vkCmdBindVertexBuffers(cb, 0, 1, buf.addr, offset.addr)
    vkCmdSetViewport(cb, 0, 1, vp.addr)
    vkCmdSetScissor(cb, 0, 1, sc.addr)
    vkCmdPushConstants(cb, r.pipelineLayout,
      VkShaderStageFlags(VK_SHADER_STAGE_VERTEX_BIT), 0, 128, pc.addr)
    vkCmdDraw(cb, r.vertexCount, 1, 0, 0)
  vkCmdEndRenderPass(cb)
  check vkEndCommandBuffer(cb), "end cmd"

proc drawFrame*(r: var VkRenderer, mvp, model: var Mat4) =
  if r.extent.width == 0 or r.extent.height == 0:
    return
  let f = r.frame mod 2
  check vkWaitForFences(r.device, 1, r.inFlight[f].addr, 1'u32, uint64.high),
    "wait fence"

  var imageIndex: uint32
  var acq = vkAcquireNextImageKHR(r.device, r.swapchain, uint64.high,
    r.imageAvailable[f], VkFence(0), imageIndex.addr)
  if acq.int32 == 0xFFFFFFFF - 1 or acq.int32 == 0x3FFFFFFF: # suboptimal
    discard
  elif acq.int32 != 0:
    # surface lost / out of date: ask for swapchain recreation next frame
    r.frame = r.frame + 1
    return

  check vkResetFences(r.device, 1, r.inFlight[f].addr), "reset fence"
  # vmath stores row-major; GLSL push-constant mat4 is column-major
  var pc = PushConstants()
  for i in 0 ..< 16:
    pc.mvp[i] = mvp[i mod 4, i div 4]
    pc.model[i] = model[i mod 4, i div 4]
  r.recordCommandBuffer(r.commandBuffers[f], imageIndex, pc)

  var waitStage = VkPipelineStageFlags(VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT)
  var si = VkSubmitInfo(
    sType: VK_STRUCTURE_TYPE_SUBMIT_INFO,
    waitSemaphoreCount: 1, pWaitSemaphores: r.imageAvailable[f].addr,
    pWaitDstStageMask: waitStage.addr,
    commandBufferCount: 1, pCommandBuffers: r.commandBuffers[f].addr,
    signalSemaphoreCount: 1, pSignalSemaphores: r.renderFinished[imageIndex].addr)
  check vkQueueSubmit(r.graphicsQueue, 1, si.addr, r.inFlight[f]), "submit"

  var pi = VkPresentInfoKHR(
    sType: VK_STRUCTURE_TYPE_PRESENT_INFO_KHR,
    waitSemaphoreCount: 1, pWaitSemaphores: r.renderFinished[imageIndex].addr,
    swapchainCount: 1, pSwapchains: r.swapchain.addr,
    pImageIndices: imageIndex.addr)
  let pr = vkQueuePresentKHR(r.graphicsQueue, pi.addr)
  if pr.int32 != 0:
    echo "present result ", pr.int32
  inc r.frame

proc recreateSwapchain*(r: var VkRenderer) =
  check vkDeviceWaitIdle(r.device), "wait idle on resize"
  r.destroySwapchainResources()
  r.createSwapchain()
  if r.extent.width == 0 or r.extent.height == 0:
    return
  r.createDepthResources()
  r.createFramebuffers()

proc destroyRenderer*(r: var VkRenderer) =
  discard vkDeviceWaitIdle(r.device)
  r.destroySwapchainResources()
  if r.pipeline.int64 != 0: vkDestroyPipeline(r.device, r.pipeline, nil)
  if r.pipelineLayout.int64 != 0:
    vkDestroyPipelineLayout(r.device, r.pipelineLayout, nil)
  if r.renderPass.int64 != 0: vkDestroyRenderPass(r.device, r.renderPass, nil)
  if r.vertexBuffer.int64 != 0: vkDestroyBuffer(r.device, r.vertexBuffer, nil)
  if r.vertexMemory.int64 != 0: vkFreeMemory(r.device, r.vertexMemory, nil)
  for s in r.imageAvailable.mitems:
    if s.int64 != 0: vkDestroySemaphore(r.device, s, nil)
  for s in r.renderFinished.mitems:
    if s.int64 != 0: vkDestroySemaphore(r.device, s, nil)
  for fnc in r.inFlight.mitems:
    if fnc.int64 != 0: vkDestroyFence(r.device, fnc, nil)
  if r.commandPool.int64 != 0: vkDestroyCommandPool(r.device, r.commandPool, nil)
  if r.device.int64 != 0: vkDestroyDevice(r.device, nil)
  if r.surface.int64 != 0: vkDestroySurfaceKHR(r.instance, r.surface, nil)
  if r.instance.int64 != 0: vkDestroyInstance(r.instance, nil)
  if r.dpy != nil:
    xCloseDisplay(r.dpy)
    r.dpy = nil

proc newRenderer*(windowXid: uint64): ref VkRenderer =
  loadVulkan()
  doAssert vkInit()
  new(result)
  var r = result[]
  r.dpy = xOpenDisplay(nil)
  doAssert r.dpy != nil, "XOpenDisplay failed"

  var appInfo = VkApplicationInfo(
    sType: VK_STRUCTURE_TYPE_APPLICATION_INFO,
    pApplicationName: "nimcad viewer",
    apiVersion: vkMakeApiVersion(0, 1, 1, 0))
  let exts = [cstring "VK_KHR_surface", cstring "VK_KHR_xlib_surface"]
  var ici = VkInstanceCreateInfo(
    sType: VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO,
    pApplicationInfo: appInfo.addr,
    enabledExtensionCount: 2,
    ppEnabledExtensionNames: cast[cstringArray](exts[0].unsafeAddr))
  when defined(vkDebug):
    proc dbgCb(severity, mtype: uint32, data: ptr VkDebugUtilsMessengerCallbackDataEXT,
        ud: pointer): uint32 {.cdecl.} =
      echo "[VK] ", $cast[cstring](data.pMessage)
      return 0
    var layers = [cstring "VK_LAYER_KHRONOS_validation"]
    ici.enabledLayerCount = 1
    ici.ppEnabledLayerNames = cast[cstringArray](layers[0].unsafeAddr)
    var dbg = VkDebugUtilsMessengerCreateInfoEXT(
      sType: 1000158001'u32, # DEBUG_UTILS_MESSENGER_CREATE_INFO
      messageSeverity: VkDebugUtilsMessageSeverityFlagsEXT(0x0000000F'u32),
      messageType: VkDebugUtilsMessageTypeFlagsEXT(0x0000000E'u32),
      pfnUserCallback: dbgCb)
    ici.pNext = dbg.addr
  check vkCreateInstance(ici.addr, nil, r.instance.addr), "instance"
  setInstance(cast[pointer](r.instance))
  vkLoad1_0()
  loadVK_KHR_surface()
  loadVK_KHR_swapchain()
  loadVK_KHR_xlib_surface()

  var sci = VkXlibSurfaceCreateInfoKHR(
    sType: VK_STRUCTURE_TYPE_XLIB_SURFACE_CREATE_INFO_KHR,
    dpy: r.dpy, window: windowXid)
  check vkCreateXlibSurfaceKHR(r.instance, sci.addr, nil, r.surface.addr),
    "xlib surface"

  var pdevCount: uint32
  check vkEnumeratePhysicalDevices(r.instance, pdevCount.addr, nil), "pdevs"
  var pdevs = newSeq[VkPhysicalDevice](pdevCount)
  check vkEnumeratePhysicalDevices(
    r.instance, pdevCount.addr, pdevs[0].addr), "pdevs"
  var bestScore = -1
  for pd in pdevs:
    var qCount: uint32
    vkGetPhysicalDeviceQueueFamilyProperties(pd, qCount.addr, nil)
    var qf = newSeq[VkQueueFamilyProperties](qCount)
    vkGetPhysicalDeviceQueueFamilyProperties(pd, qCount.addr, qf[0].addr)
    var found = false
    for qi in 0 ..< int(qCount):
      var sup: VkBool32
      discard vkGetPhysicalDeviceSurfaceSupportKHR(
        pd, qi.uint32, r.surface, sup.addr)
      if sup == VK_TRUE and (qf[qi].queueFlags.uint32 and VK_QUEUE_GRAPHICS_BIT) != 0:
        var extCount: uint32
        discard vkEnumerateDeviceExtensionProperties(pd, nil, extCount.addr, nil)
        var devExts = newSeq[VkExtensionProperties](extCount)
        discard vkEnumerateDeviceExtensionProperties(pd, nil, extCount.addr,
          devExts[0].addr)
        var hasSwap = false
        for e in devExts:
          if $cast[cstring](e.extensionName.addr) == "VK_KHR_swapchain":
            hasSwap = true
            break
        if hasSwap:
          var props: VkPhysicalDeviceProperties
          vkGetPhysicalDeviceProperties(pd, props.addr)
          let score =
            case props.deviceType
            of VK_PHYSICAL_DEVICE_TYPE_DISCRETE_GPU: 3
            of VK_PHYSICAL_DEVICE_TYPE_INTEGRATED_GPU: 2
            else: 1
          if score > bestScore:
            bestScore = score
            r.pdev = pd
            r.queueFamily = qi.uint32
            found = true
        break
    if found and bestScore == 3:
      break
  doAssert r.pdev.int64 != 0, "no suitable vulkan device"

  var prio = 1.0'f32
  var qci = VkDeviceQueueCreateInfo(
    sType: VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO,
    queueFamilyIndex: r.queueFamily,
    queueCount: 1, pQueuePriorities: prio.addr)
  var feat = VkPhysicalDeviceFeatures()
  let devExts = [cstring "VK_KHR_swapchain"]
  var dci = VkDeviceCreateInfo(
    sType: VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO,
    queueCreateInfoCount: 1, pQueueCreateInfos: qci.addr,
    pEnabledFeatures: feat.addr,
    enabledExtensionCount: 1,
    ppEnabledExtensionNames: cast[cstringArray](devExts[0].unsafeAddr))
  check vkCreateDevice(r.pdev, dci.addr, nil, r.device.addr), "device"
  vkGetDeviceQueue(r.device, r.queueFamily, 0, r.graphicsQueue.addr)

  r.createSwapchain()
  r.createDepthResources()
  r.createRenderPass()
  r.createPipeline()
  r.createFramebuffers()

  var cpci = VkCommandPoolCreateInfo(
    sType: VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO,
    flags: VkCommandPoolCreateFlags(VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT), # reset command buffers individually
    queueFamilyIndex: r.queueFamily)
  check vkCreateCommandPool(r.device, cpci.addr, nil, r.commandPool.addr),
    "command pool"
  var cbai = VkCommandBufferAllocateInfo(
    sType: VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO,
    commandPool: r.commandPool,
    level: 0'u32, # primary
    commandBufferCount: 2)
  check vkAllocateCommandBuffers(r.device, cbai.addr, r.commandBuffers[0].addr),
    "command buffers"
  for i in 0 ..< 2:
    var sci2 = VkSemaphoreCreateInfo(
      sType: VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO)
    var fci = VkFenceCreateInfo(sType: VK_STRUCTURE_TYPE_FENCE_CREATE_INFO,
      flags: VkFenceCreateFlags(1'u32)) # signaled
    check vkCreateSemaphore(r.device, sci2.addr, nil, r.imageAvailable[i].addr),
      "semaphore"
    check vkCreateFence(r.device, fci.addr, nil, r.inFlight[i].addr), "fence"
  r.renderFinished.setLen(r.swapImages.len)
  for i in 0 ..< r.swapImages.len:
    var sci2 = VkSemaphoreCreateInfo(
      sType: VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO)
    check vkCreateSemaphore(r.device, sci2.addr, nil, r.renderFinished[i].addr),
      "semaphore"

  result[] = r


proc checkSwapchainSize*(r: var VkRenderer): bool =
  ## Recreate the swapchain when the surface's actual extent differs from
  ## the one in use (X may resize the window without the toolkit noticing).
  ## Returns true when a recreation happened.
  var caps: VkSurfaceCapabilitiesKHR
  discard vkGetPhysicalDeviceSurfaceCapabilitiesKHR(r.pdev, r.surface, caps.addr)
  let ce = caps.currentExtent
  if ce.width != 0 and ce.height != 0 and
      (ce.width != r.extent.width or ce.height != r.extent.height):
    r.recreateSwapchain()
    result = true
