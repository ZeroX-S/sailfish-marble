// SPDX-License-Identifier: MIT
// One stock EGL context. Two clears, plus a triangle that covers the
// entire surface in draw mode. No Wayland connection or display surface.
static GLuint load(GLenum type,const char *src) {
    GLuint shader=glCreateShader(type);
    glShaderSource(shader,1,&src,NULL);
    glCompileShader(shader);
    GLint ok=0;
    glGetShaderiv(shader,GL_COMPILE_STATUS,&ok);
    if(!ok)exit(22);
    return shader;
}
static GLuint make_program(void) {
    GLuint v=load(GL_VERTEX_SHADER,"attribute vec2 p;void main(){gl_Position=vec4(p,0.,1.);}");
    GLuint f=load(GL_FRAGMENT_SHADER,"precision mediump float;uniform vec4 rgba;void main(){gl_FragColor=rgba;}");
    GLuint p=glCreateProgram();
    glBindAttribLocation(p,0,"p");glAttachShader(p,v);glAttachShader(p,f);
    glLinkProgram(p);
    GLint ok=0;
    glGetProgramiv(p,GL_LINK_STATUS,&ok);
    if(!ok)exit(23);
    glDeleteShader(v);glDeleteShader(f);
    return p;
}
static int span(int w,int h,int i,GLuint prog) {
    static const GLfloat verts[]={-1,-1, 3,-1, -1,3};
    GLfloat r=(i==1)?1:0;
    mark("fill",i);
    glViewport(0,0,w,h);
    glDisable(GL_DITHER);
    if(prog)glClearColor(.125f,.25f,1,0);
    else glClearColor(r,.25f,.5f,1);
    glClear(GL_COLOR_BUFFER_BIT);
    if(prog){
        glUseProgram(prog);
        glUniform4f(glGetUniformLocation(prog,"rgba"),r,.25f,.5f,1.f);
        glVertexAttribPointer(0,2,GL_FLOAT,GL_FALSE,0,verts);
        glEnableVertexAttribArray(0);
        glDrawArrays(GL_TRIANGLES,0,3);
    }
    glFinish();
    mark("complete",i);
    if(glGetError()!=GL_NO_ERROR)return 24;
    unsigned char data[4]={};
    glReadPixels(w/2,h/2,1,1,GL_RGBA,GL_UNSIGNED_BYTE,data);
    if(glGetError()!=GL_NO_ERROR || data[0]!=(r?255:0)||data[1]<63||data[1]>64||data[2]<127||data[2]>128||data[3]!=255)return 25;
    printf("pixel=%d|rgba=%u,%u,%u,%u\n",i,data[0],data[1],data[2],data[3]);
    mark("sampled",i);
    return 0;
}
struct job {const char *key;int w,h,depth,draw;};
static const struct job jobs[]={
 {"tiny",8,8,0,0},{"tile",8,8,0,1},
 {"icon",128,128,0,1},{"cover",456,730,0,1},{"coverds",456,730,1,1},
 {"panel",1080,2400,0,1},{"panelds",1080,2400,1,1},{"panelclear",1080,2400,0,0},
 {"narrow",320,640,0,1},{"square",512,512,0,1},{"wide",960,1200,0,1},
 {"recheck",456,730,0,1}
};
